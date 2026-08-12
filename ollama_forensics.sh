#!/usr/bin/env bash
#
# ollama_forensics.sh — 기간 지정 ollama 사용 점검
# Part of: server-monitoring-scripts
#
# Author:    DongJu Kim (@gggg8657)
# Copyright: (c) 2026 DongJu Kim. All rights reserved.
# License:   MIT (see LICENSE)
# Repo:      https://github.com/gggg8657/server-monitoring-scripts
#
# ollama_forensics.sh
set -euo pipefail

SINCE="${1:-}"
UNTIL="${2:-}"

# Usage hint
if [[ -z "$SINCE" || -z "$UNTIL" ]]; then
  echo "Usage: sudo $0 --since '2025-08-01' --until '2025-09-30'"
  exit 1
fi

# Parse args
for i in "$@"; do
  case $i in
    --since*)
      SINCE="${i#*=}"; shift;;
    --until*)
      UNTIL="${i#*=}"; shift;;
    *)
      ;;
  esac
done

echo "### Time window: $SINCE .. $UNTIL"
echo

# 1) System binary & candidates
echo "### [1] System binary"
if command -v ollama >/dev/null 2>&1; then
  BIN="$(command -v ollama)"
  ls -l "$BIN"
  file "$BIN" || true
else
  echo "ollama not in PATH"
  ls -l /usr/local/bin/ollama /usr/bin/ollama 2>/dev/null || true
fi
echo

# 2) Who likely installed (auth/syslog + install.sh)
echo "### [2] Install traces (auth/syslog/snoopy)"
for LOG in /var/log/auth.log /var/log/syslog; do
  if [[ -f "$LOG" ]]; then
    echo "--- grep install.sh in $LOG"
    awk -v s="$SINCE" -v u="$UNTIL" '
      BEGIN{ cmd="date -d \"" s "\" +%s"; cmd | getline S; close(cmd);
             cmd="date -d \"" u "\" +%s"; cmd | getline U; close(cmd) }
      { 
        # naive parse: rely on current year; adjust if needed
        gsub(/  /," ",$0);
        dt=sprintf("%s %s %s", $1, $2, $3);
      }
      {print}
    ' "$LOG" | grep -iE 'ollama|install.sh|usermod|/usr/local/bin/ollama|systemctl.*ollama' || true
  fi
done
echo

# 3) snoopy/auditd detailed
echo "### [3] Snoopy/auditd commands mentioning ollama/docker"
grep -hiE 'ollama|docker|install.sh|systemctl.*ollama' /var/log/auth.log* 2>/dev/null | sed -e 's/\x1b\\[[0-9;]*m//g' | tail -n 200
if command -v ausearch >/dev/null 2>&1; then
  echo "--- auditd (ausearch)"
  ausearch --start "$SINCE" --end "$UNTIL" -k ollama 2>/dev/null || true
  ausearch --start "$SINCE" --end "$UNTIL" -m EXECVE -sv yes 2>/dev/null | grep -iE 'ollama|install.sh|docker' | tail -n 200 || true
fi
echo

# 4) Docker pull attribution
echo "### [4] Docker pulls/events for ollama"
if systemctl is-active --quiet docker 2>/dev/null; then
  journalctl -u docker --since "$SINCE" --until "$UNTIL" 2>/dev/null | grep -iE 'pull|ollama/ollama' | tail -n 200 || true
  docker events --since "$SINCE" --until "$UNTIL" 2>/dev/null | grep -iE 'pull|ollama/ollama' | tail -n 200 || true
else
  echo "docker not active or no permission"
fi
echo

# ── © 2026 DongJu Kim · 기간 지정 로그 상관분석 + 모델 스토리지 소유권 스캔 (original) · MIT ──
# 5) Model storage: common locations
echo "### [5] Model storage ownership & manifests"
CANDIDATES="/var/lib/ollama /usr/share/ollama /usr/local/share/ollama /data/*/ollama_models /home/*/.ollama /home/*/.cache/ollama"
for p in $CANDIDATES; do
  for d in $p; do
    if [[ -d "$d" ]]; then
      echo "-- $d (owner=$(stat -c %U:%G \"$d\"), size=$(du -sh \"$d\" 2>/dev/null | awk '{print $1}'))"
      find "$d" -maxdepth 3 -type f -name 'manifest*' -printf '%TY-%Tm-%Td %TH:%TM %u %p\n' 2>/dev/null | sort | tail -n 20
    fi
  done
done
echo

# 6) Users’ shell history hits
echo "### [6] Users' history hits (ollama/pull/run/systemctl/install.sh)"
for h in /home/*/.bash_history; do
  u=$(basename "$(dirname "$h")")
  hit=$(grep -iE 'ollama|install.sh|systemctl .*ollama|docker .*ollama|OLLAMA_MODELS|ollama (pull|run|serve|list|rm)' "$h" 2>/dev/null | wc -l)
  if [[ "$hit" -gt 0 ]]; then
    echo "-- $u ($h) hits: $hit"
    grep -inE 'ollama|install.sh|systemctl .*ollama|docker .*ollama|OLLAMA_MODELS|ollama (pull|run|serve|list|rm)' "$h" 2>/dev/null | tail -n 30
    echo
  fi
done

echo "### done"
