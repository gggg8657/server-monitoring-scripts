#!/bin/bash
#
# resource_monitor.sh — GPU/CPU/RAM 사용 현황 텔레그램 알림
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

MSG="[실시간 리소스 모니터링]\n\n"

# ── © 2026 DongJu Kim · nvidia-smi Processes 테이블 robust 파서 (original) · MIT ──
# nvidia-smi 표준 테이블 robust 파싱 (H100 호환, 데이터 줄만, 가독성 개선, 전체 명령어 추가)
MSG+="===== 🟩 GPU별 점유 프로세스 (nvidia-smi 기준) =====\n"
NVS_TMP=/tmp/nvsmi.txt
NVS_PROC_MSG=/tmp/gpu_proc_msg.txt
nvidia-smi > $NVS_TMP
> $NVS_PROC_MSG
awk '/Processes:/ {flag=1; next} /^\+/ {flag=0} flag' $NVS_TMP | grep '^|' | while read -r line; do
  line_nopipes=$(echo "$line" | sed 's/^|//;s/|$//')
  read -a fields <<< "$line_nopipes"
  # 데이터 줄만(숫자 GPU, 숫자 PID)
  if [[ "${fields[0]}" =~ ^[0-9]+$ && "${fields[3]}" =~ ^[0-9]+$ ]]; then
    gpu=${fields[0]}
    pid=${fields[3]}
    mem=${fields[-2]}
    pname="${fields[@]:5:${#fields[@]}-7}"
    user=$(ps -o user= -p $pid 2>/dev/null | xargs)
    cmd=$(ps -o comm= -p $pid 2>/dev/null | xargs)
    fullcmd=$(ps -o args= -p $pid 2>/dev/null | xargs)
    printf "  🟦 GPU:%-2s | PID:%-8s | USER:%-10s | CMD:%-10s | MEM:%8s | %s\n      ↳ %s\n" "$gpu" "$pid" "$user" "$cmd" "$mem" "$pname" "$fullcmd" >> $NVS_PROC_MSG
  fi
done
if [ -s $NVS_PROC_MSG ]; then
  MSG+="$(cat $NVS_PROC_MSG)\n"
else
  MSG+="  (실행 중인 GPU 프로세스 없음)\n"
fi

# 상위 CPU 사용 프로세스
MSG+="\n===== 🟧 상위 CPU 사용 프로세스 =====\n"
MSG+="USER        PID     %CPU   %MEM   COMMAND\n"
sudo ps -eo user,pid,pcpu,pmem,comm --sort=-pcpu | head -n 6 | tail -n +2 > /tmp/top_cpu.txt
MSG+="$(cat /tmp/top_cpu.txt)\n"

# 상위 RAM 사용 프로세스
MSG+="\n===== 🟨 상위 RAM 사용 프로세스 =====\n"
MSG+="USER        PID     %CPU   %MEM   COMMAND\n"
sudo ps -eo user,pid,pcpu,pmem,comm --sort=-pmem | head -n 6 | tail -n +2 > /tmp/top_mem.txt
MSG+="$(cat /tmp/top_mem.txt)\n"

# 전체 메모리/CPU 사용량 요약
MSG+="\n===== 🟦 전체 메모리/CPU 사용량 요약 =====\n"
MSG+="$(free -h | sed 's/$/\\n/')"
MSG+="$(top -b -n 1 | grep 'Cpu(s)')\n"

# 메시지 길이 제한 (텔레그램 최대 4096자)
MSG=$(echo -e "$MSG" | head -c 4000)

curl -s -X POST "https://api.telegram.org/bot${BOT_TOKEN}/sendMessage" \
     --data-urlencode "chat_id=${CHAT_ID}" \
     --data-urlencode "text=${MSG}" 