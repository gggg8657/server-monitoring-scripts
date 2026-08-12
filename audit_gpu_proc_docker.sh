#!/usr/bin/env bash
#
# audit_gpu_proc_docker.sh — 장기 실행 프로세스·GPU·도커 감사 (CSV 저장)
# Part of: server-monitoring-scripts
#
# Author:    DongJu Kim (@gggg8657)
# Copyright: (c) 2026 DongJu Kim. All rights reserved.
# License:   MIT (see LICENSE)
# Repo:      https://github.com/gggg8657/server-monitoring-scripts
#
set -euo pipefail

# ===== Config =====
MAX_AGE_SECONDS="${MAX_AGE_SECONDS:-86400}"   # 24h
OUTDIR="audit_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$OUTDIR"

PS_FIELDS="pid,user,etimes,etime,pcpu,pmem,stat,lstart,cmd"
PS_SORT="-etimes"   # longest running first
GPU_AVAILABLE=0
DOCKER_AVAILABLE=0

command -v nvidia-smi >/dev/null 2>&1 && GPU_AVAILABLE=1 || true
command -v docker >/dev/null 2>&1 && DOCKER_AVAILABLE=1 || true

# ===== Helpers =====
# ── © 2026 DongJu Kim · 프로세스/GPU/도커 감사 파이프라인 + 헬퍼 (original) · MIT ──
sec_to_human() { # seconds -> "Xd Yh Zm"
  local total=$1 d h m
  d=$(( total/86400 )); total=$(( total%86400 ))
  h=$(( total/3600 ));  total=$(( total%3600 ))
  m=$(( total/60 ))
  printf "%dd %dh %dm" "$d" "$h" "$m"
}

get_pkg_owner_deb() {
  # dpkg -S on file path, return "pkgname" or "-"
  local f="$1"
  dpkg -S "$f" 2>/dev/null | head -n1 | cut -d: -f1 || echo "-"
}

get_pkg_owner_rpm() {
  local f="$1"
  rpm -qf "$f" 2>/dev/null | head -n1 || echo "-"
}

find_copyright_deb() {
  # try to locate /usr/share/doc/<pkg>/copyright
  local pkg="$1"
  if [ "$pkg" = "-" ] || [ -z "$pkg" ]; then echo "-"; return; fi
  local path="/usr/share/doc/$pkg/copyright"
  [ -r "$path" ] && echo "$path" || echo "-"
}

license_flag_from_path() {
  # Heuristics: suspicious if in home, /usr/local, conda, venv, tmp
  local p="$1" flag=""
  if [[ "$p" =~ ^/home/ ]]; then flag+="HOME_BIN;"
  fi
  if [[ "$p" =~ ^/usr/local/ ]]; then flag+="USR_LOCAL;"
  fi
  if [[ "$p" =~ /conda/|/envs/|/site-packages/|/.venv/ ]]; then flag+="VENV_OR_CONDA;"
  fi
  if [[ "$p" =~ ^/tmp/|^/var/tmp/ ]]; then flag+="TMP_PATH;"
  fi
  echo "${flag:-OK}"
}

hash_or_dash() {
  local f="$1"
  if [ -r "$f" ]; then sha256sum "$f" | awk '{print $1}'; else echo "-"; fi
}

# Build PID -> ports map
declare -A PID_PORTS
while read -r line; do
  # ss -lptn outputs lines that contain 'pid=1234'
  pid=$(awk -F'pid=' '{print $2}' <<<"$line" | cut -d',' -f1 | tr -d ' ')
  port=$(awk '{print $5}' <<<"$line")  # local address:port
  [ -n "${pid:-}" ] && PID_PORTS["$pid"]+="${port},"
done < <(ss -lptn 2>/dev/null || true)

# GPU process map
GPU_CSV="$OUTDIR/gpu_processes.csv"
if [ $GPU_AVAILABLE -eq 1 ]; then
  nvidia-smi --query-compute-apps=pid,process_name,used_gpu_memory,gpu_uuid --format=csv,noheader 2>/dev/null \
    | sed 's/ MiB//g' > "$GPU_CSV" || true
fi

# ===== Process Audit =====
PROC_CSV="$OUTDIR/process_audit.csv"
echo "pid,user,elapsed_s,elapsed_human,pcpu,pmem,stat,start_time,exe_path,sha256,ports,package,license_file,flags,cmd" > "$PROC_CSV"

while IFS= read -r line; do
  # Skip header
  [[ "$line" == *"PID"* && "$line" == *"CMD"* ]] && continue

  pid=$(awk '{print $1}' <<<"$line")
  user=$(awk '{print $2}' <<<"$line")
  etimes=$(awk '{print $3}' <<<"$line")
  etime_h=$(awk '{print $4}' <<<"$line")
  pcpu=$(awk '{print $5}' <<<"$line")
  pmem=$(awk '{print $6}' <<<"$line")
  stat=$(awk '{print $7}' <<<"$line")
  # lstart is col 8..13 (6 tokens)
  lstart=$(awk '{print $(8)" "$(9)" "$(10)" "$(11)" "$(12)" "$(13)}' <<<"$line")
  cmd=$(cut -d' ' -f14- <<<"$line")

  # Filter by MAX_AGE_SECONDS
  if [ "$etimes" -lt "$MAX_AGE_SECONDS" ]; then
    continue
  fi

  # Resolve exe
  exe_path="-"
  if [ -e "/proc/$pid/exe" ]; then
    exe_path=$(readlink -f "/proc/$pid/exe" || echo "-")
  fi

  sha="-"
  [ "$exe_path" != "-" ] && sha=$(hash_or_dash "$exe_path")

  ports="${PID_PORTS[$pid]:-}"

  # Package owner & license file
  pkg="-"
  lic="-"
  if command -v dpkg >/dev/null 2>&1; then
    pkg=$(get_pkg_owner_deb "${exe_path:-/nonexistent}")
    lic=$(find_copyright_deb "$pkg")
  elif command -v rpm >/dev/null 2>&1; then
    pkg=$(get_pkg_owner_rpm "${exe_path:-/nonexistent}")
    lic="-"
  fi

  flags=$(license_flag_from_path "${exe_path:-}")
  # GPU mark (optional)
  if [ -f "$GPU_CSV" ] && grep -q "^$pid," "$GPU_CSV"; then
    flags="GPU_USE;${flags}"
  fi

  # CSV-safe quoting for cmd
  safe_cmd=$(printf '%q' "$cmd")
  echo "$pid,$user,$etimes,\"$(sec_to_human "$etimes")\",$pcpu,$pmem,$stat,\"$lstart\",\"$exe_path\",\"$sha\",\"$ports\",\"$pkg\",\"$lic\",\"$flags\",$safe_cmd" \
    >> "$PROC_CSV"
done < <(ps -eo $PS_FIELDS --sort=$PS_SORT --no-header)

# ===== Docker Audit =====
if [ $DOCKER_AVAILABLE -eq 1 ]; then
  CONT_CSV="$OUTDIR/docker_containers.csv"
  IMG_CSV="$OUTDIR/docker_images.csv"

  echo "container_id,name,image,created,uptime,status,ports,user,command,flag" > "$CONT_CSV"
  docker ps --no-trunc --format '{{.ID}},{{.Names}},{{.Image}},{{.CreatedAt}},{{.RunningFor}},{{.Status}},{{.Ports}},{{.RunningFor}},{{.Command}}' \
    | while IFS=, read -r id name image created running status ports uptime cmd; do
        # User field via inspect (may be empty)
        run_user=$(docker inspect -f '{{.Config.User}}' "$id" 2>/dev/null || echo "")
        flag=""
        # Listening ports present?
        [[ -n "$ports" ]] && flag+="PORTS;"
        # root user?
        [[ -z "$run_user" || "$run_user" == "0" || "$run_user" == "root" ]] && flag+="ROOT_USER;"
        echo "$id,$name,$image,$created,$uptime,$status,\"$ports\",\"$run_user\",\"$cmd\",\"${flag:-OK}\"" >> "$CONT_CSV"
      done

  echo "image_id,repository,tag,digest,created,size,author,source,license_label,flag" > "$IMG_CSV"
  # List images with repo:tag
  docker images --no-trunc --format '{{.Repository}}:{{.Tag}},{{.ID}},{{.Digest}},{{.CreatedAt}},{{.Size}}' \
    | while IFS=, read -r repotag imgid digest created size; do
        repo="${repotag%:*}"
        tag="${repotag##*:}"
        author=$(docker inspect -f '{{index .Config.Labels "org.opencontainers.image.authors"}}' "$imgid" 2>/dev/null || echo "")
        source=$(docker inspect -f '{{index .Config.Labels "org.opencontainers.image.source"}}' "$imgid" 2>/dev/null || echo "")
        license=$(docker inspect -f '{{index .Config.Labels "org.opencontainers.image.licenses"}}' "$imgid" 2>/dev/null || echo "")
        flag=""
        [[ -z "$license" || "$license" == "<no value>" ]] && flag+="NO_LICENSE_LABEL;"
        echo "$imgid,$repo,$tag,$digest,$created,$size,\"$author\",\"$source\",\"$license\",\"${flag:-OK}\"" >> "$IMG_CSV"
      done
else
  echo "[INFO] docker not found; skipping Docker audit." | tee "$OUTDIR/_notes.txt"
fi

# ===== Summary =====
SUMMARY="$OUTDIR/SUMMARY.txt"
{
  echo "=== Audit Summary ($(date)) ==="
  echo "Threshold (age): ${MAX_AGE_SECONDS}s ($(sec_to_human "$MAX_AGE_SECONDS"))"
  echo
  echo "Process report: $PROC_CSV"
  [ -f "$GPU_CSV" ] && echo "GPU processes: $GPU_CSV"
  if [ $DOCKER_AVAILABLE -eq 1 ]; then
    echo "Docker containers: $CONT_CSV"
    echo "Docker images:     $IMG_CSV"
  fi
  echo
  echo "Flags meaning:"
  echo "  GPU_USE           - nvidia-smi에서 GPU compute 프로세스로 탐지"
  echo "  HOME_BIN          - /home 하위 바이너리(출처 불명 가능)"
  echo "  USR_LOCAL         - /usr/local 하위(로컬 설치)"
  echo "  VENV_OR_CONDA     - 가상환경/콘다 내부 실행파일"
  echo "  TMP_PATH          - /tmp, /var/tmp 하위 실행파일"
  echo "  NO_LICENSE_LABEL  - Docker 이미지에 라이선스 라벨 없음"
  echo "  ROOT_USER         - 컨테이너가 root 사용자로 실행"
  echo "  PORTS             - 컨테이너가 포트 노출"
  echo
  echo "Next steps:"
  echo "  - process_audit.csv에서 flags != OK, elapsed_s 큰 항목 우선 점검"
  echo "  - exe_path가 HOME_BIN/USR_LOCAL/VENV_OR_CONDA인 경우 패키지/라이선스 확인"
  echo "  - docker_images.csv에서 NO_LICENSE_LABEL 이미지 소유자/소스 확인"
} > "$SUMMARY"

echo "[OK] Reports written to: $OUTDIR"
