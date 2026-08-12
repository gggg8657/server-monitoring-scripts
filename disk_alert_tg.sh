#!/bin/bash
#
# disk_alert_tg.sh — 디스크 사용량 초과 시 상세 분석 텔레그램 알림
# Part of: server-monitoring-scripts
#
# Author:    DongJu Kim (@gggg8657)
# Copyright: (c) 2026 DongJu Kim. All rights reserved.
# License:   MIT (see LICENSE)
# Repo:      https://github.com/gggg8657/server-monitoring-scripts
#
envfile=".env"
if [ -f "$envfile" ]; then
  export $(grep -v '^#' "$envfile" | xargs)
fi
BOT_TOKEN=$TELEGRAM_BOT_TOKEN
CHAT_ID=$TELEGRAM_CHAT_ID
THRESHOLD="${THRESHOLD:-80}"   # 디스크 경보 임계치(%), 기본 80

DISK="../"
USAGE=$(df -h "$DISK" | awk 'NR==2 {gsub("%", "", $5); print $5}')


# 1. 가장 큰 마운트포인트 찾기
LARGEST_MOUNT=$(df --output=target,used | awk 'NR>1 {print $2, $1}' | sort -nr | head -1 | awk '{print $2}')

# 2. 유저별 사용량 TOP5 (용량 기준)
MOUNT_USER_USAGE_RAW=$(find $LARGEST_MOUNT \( -path /proc -o -path /sys -o -path /dev \) -prune -o -type f -printf '%u %s\n' 2>/dev/null | awk '{a[$1]+=$2} END{for(u in a) if(a[u]>0) print a[u],u}' | sort -nr | head -5)
MOUNT_USER_USAGE_FMT=""
MOUNT_USER_LIST=()
echo "" > /tmp/mount_user_usage_fmt.txt
idx=1
while read -r line; do
  user=$(echo "$line" | awk '{print $2}')
  size=$(echo "$line" | awk 'NF==0{next} {printf "%.1f", $1/1024/1024}')
  if [ -z "$size" ]; then size="0.0"; fi
  echo "  $idx. $user  (${size}MB)" >> /tmp/mount_user_usage_fmt.txt
  MOUNT_USER_LIST+=("$user")
  idx=$((idx+1))
done <<< "$MOUNT_USER_USAGE_RAW"
MOUNT_USER_USAGE_FMT=$(cat /tmp/mount_user_usage_fmt.txt)
if [ -z "$MOUNT_USER_USAGE_FMT" ]; then
  MOUNT_USER_USAGE_FMT="  데이터 없음"
fi

# 3. 각 유저별 주요 사용 경로 TOP3
MOUNT_USER_PATHS_FMT=""
for user in "${MOUNT_USER_LIST[@]}"; do
  USER_PATHS=$(find $LARGEST_MOUNT \( -path /proc -o -path /sys -o -path /dev \) -prune -o -type f -user "$user" -printf '%h %s\n' 2>/dev/null | awk '{a[$1]+=$2} END{for(d in a) if(a[d]>0) print a[d],d}' | sort -nr | head -3)
  if [ -z "$USER_PATHS" ]; then
    MOUNT_USER_PATHS_FMT="${MOUNT_USER_PATHS_FMT}
    ------------------------------

[${user} 주요 사용 경로]
    데이터 없음
"
  else
    MOUNT_USER_PATHS_FMT="${MOUNT_USER_PATHS_FMT}
    ------------------------------

[${user} 주요 사용 경로]
"
    idx2=1
    while read -r pathline; do
      size=$(echo "$pathline" | awk '{printf "%.1f", $1/1024/1024}')
      if [ -z "$size" ]; then size="0.0"; fi
      dir=$(echo "$pathline" | cut -d' ' -f2-)
      MOUNT_USER_PATHS_FMT="${MOUNT_USER_PATHS_FMT}    $idx2. $dir  (${size}MB)
"
      idx2=$((idx2+1))
    done <<< "$USER_PATHS"
  fi
done

# 4. 디렉토리별(참고) 정보 (상위 5개)
MOUNT_TOP_DIRS=$(du -xm --max-depth=1 $LARGEST_MOUNT 2>/dev/null | sort -nr | head -6 | tail -5 | while read size dir; do owner=$(stat -c '%U' "$dir" 2>/dev/null); echo "$dir : ${size}MB (owner: $owner)"; done)
MOUNT_TOP_DIRS_FMT=""
while read -r dirline; do
  dir=$(echo "$dirline" | awk -F' :' '{print $1}')
  size=$(echo "$dirline" | awk -F' :' '{print $2}' | awk '{print $1}')
  owner=$(echo "$dirline" | awk -F'owner: ' '{print $2}')
  if [ -z "$size" ]; then size="0"; fi
  MOUNT_TOP_DIRS_FMT="${MOUNT_TOP_DIRS_FMT}  $dir : ${size}MB (owner: $owner)
"
done <<< "$MOUNT_TOP_DIRS"

# ── © 2026 DongJu Kim · 유저별 사용량 집계 + 숫자 포맷 로직 (original) · MIT ──
# 숫자 콤마 함수
comma() {
  echo "$1" | awk '{n=$1; s=""; while(n>=1000){s=","sprintf("%03d",n%1000) s; n=int(n/1000)}; s=n s; print s}'
}

if [ "$1" == "test" ]; then
  # 1. 유저별 전체 사용량 TOP5 (sudo)
  USER_USAGE_RAW=$(sudo find / -xdev -type f -printf '%u %s\n' 2>/dev/null | awk '{a[$1]+=$2} END{for(u in a) if(a[u]>0) print a[u],u}' | sort -nr | head -5)
  USER_LIST=()
  USER_USAGE_FMT=""
  echo "" > /tmp/user_usage_fmt.txt
  idx=1
  while read -r line; do
    user=$(echo "$line" | awk '{print $2}')
    size=$(echo "$line" | awk 'NF==0{next} {printf "%.1f", $1/1024/1024}')
    size_c=$(comma "${size%.*}")
    size_fmt="$size_c.${size#*.}MB"
    printf "  %-2d. %-10s (%10s)\n" "$idx" "$user" "$size_fmt" >> /tmp/user_usage_fmt.txt
    USER_LIST+=("$user")
    idx=$((idx+1))
  done <<< "$USER_USAGE_RAW"
  USER_USAGE_FMT=$(cat /tmp/user_usage_fmt.txt)
  if [ -z "$USER_USAGE_FMT" ]; then
    USER_USAGE_FMT="  데이터 없음\n"
  fi

  # 2. 각 유저별 주요 사용 경로 TOP3 (sudo)
  USER_PATHS_FMT=""
  echo "" > /tmp/user_paths_fmt.txt
  for user in "${USER_LIST[@]}"; do
    PATHS=$(sudo find / -xdev -type f -user "$user" -printf '%h %s\n' 2>/dev/null | awk '{a[$1]+=$2} END{for(d in a) if(a[d]>0) print a[d],d}' | sort -nr | head -3)
    if [ -z "$PATHS" ]; then
      USER_PATHS_FMT="${USER_PATHS_FMT}
      ------------------------------

[${user} 주요 사용 경로]
    데이터 없음
"
    else
      USER_PATHS_FMT="${USER_PATHS_FMT}
      ------------------------------

[${user} 주요 사용 경로]
"
      idx2=1
      while read -r pathline; do
        size=$(echo "$pathline" | awk '{printf "%.1f", $1/1024/1024}')
        size_c=$(comma "${size%.*}")
        size_fmt="$size_c.${size#*.}MB"
        dir=$(echo "$pathline" | cut -d' ' -f2-)
        printf "    %-2d. %-70s (%10s)\n" "$idx2" "$dir" "$size_fmt" >> /tmp/user_paths_fmt.txt
        idx2=$((idx2+1))
      done <<< "$PATHS"
      USER_PATHS_FMT="${USER_PATHS_FMT}$(cat /tmp/user_paths_fmt.txt)"
      echo "" > /tmp/user_paths_fmt.txt
    fi
  done

  # 3. 디렉토리별(참고) (sudo)
  echo "" > /tmp/top_dirs_fmt.txt
  TOP_DIRS=$(sudo du -xm --max-depth=1 / 2>/dev/null | sort -nr | head -6 | tail -5 | while read size dir; do owner=$(stat -c '%U' "$dir" 2>/dev/null); echo "$dir : ${size}MB (owner: $owner)"; done)
  TOP_DIRS_FMT=""
  while read -r dirline; do
    dir=$(echo "$dirline" | awk -F' :' '{print $1}')
    size=$(echo "$dirline" | awk -F' :' '{print $2}' | awk '{print $1}')
    size_c=$(comma "$size")
    owner=$(echo "$dirline" | awk -F'owner: ' '{print $2}')
    printf "  %-20s : %8sMB (owner: %s)\n" "$dir" "$size_c" "$owner" >> /tmp/top_dirs_fmt.txt
  done <<< "$TOP_DIRS"
  TOP_DIRS_FMT=$(cat /tmp/top_dirs_fmt.txt)
  echo "" > /tmp/top_dirs_fmt.txt

  # LARGEST_PATH, LARGEST_USER 계산
  LARGEST_PATH=""
  LARGEST_USER=""
  LARGEST_INFO=$(df --output=target,used | awk 'NR>1 {print $2, $1}' | sort -nr | head -5 | while read used mount; do
    user=$(sudo find $mount -xdev -type f -printf '%u %s\n' 2>/dev/null | awk '{a[$1]+=$2} END{maxu=""; maxs=0; for(u in a) if(a[u]>maxs){maxu=u; maxs=a[u]} if(maxu!="") print maxu,maxs}' | sort -nrk2 | head -1)
    if [ -n "$user" ]; then echo "$mount $user"; fi
  done | sort -nrk3 | head -1)
  if [ -n "$LARGEST_INFO" ]; then
    LARGEST_PATH=$(echo "$LARGEST_INFO" | awk '{print $1}')
    LARGEST_USER=$(echo "$LARGEST_INFO" | awk '{print $2}')
  fi

  # 4. 메시지 생성 및 전송 (실제 줄바꿈 적용)
  MESSAGE="🚨[$(hostname)] 디스크 사용량 ${USAGE}% 초과\n서버 상태 점검 필요\n가장 큰 마운트: $LARGEST_PATH\n최대 사용 유저: $LARGEST_USER
━━━━━━━━━━━━━━━━━━━━━━
🔸 유저별 사용량 TOP5
$USER_USAGE_FMT
$USER_PATHS_FMT
━━━━━━━━━━━━━━━━━━━━━━
🔸 디렉토리별(참고)
$TOP_DIRS_FMT"
  curl -s -X POST "https://api.telegram.org/bot${BOT_TOKEN}/sendMessage" \
       --data-urlencode "chat_id=${CHAT_ID}" \
       --data-urlencode "text=${MESSAGE}"
  exit 0
fi

if [ "$USAGE" -ge "$THRESHOLD" ]; then
  MESSAGE="🚨[$(hostname)] 디스크 사용량 ${USAGE}% 초과

  가장 큰 마운트: $LARGEST_PATH
  최대 사용 유저: $LARGEST_USER"
  curl -s -X POST https://api.telegram.org/bot${BOT_TOKEN}/sendMessage \
       -d chat_id=${CHAT_ID} \
       -d text="$MESSAGE"
fi
