#!/bin/bash
#
# check_ollama_install.sh — ollama 설치 흔적·캐시 점검
# Part of: server-monitoring-scripts
#
# Author:    DongJu Kim (@gggg8657)
# Copyright: (c) 2026 DongJu Kim. All rights reserved.
# License:   MIT (see LICENSE)
# Repo:      https://github.com/gggg8657/server-monitoring-scripts
#
# ollama 설치 경로·패키지 로그·캐시 디렉토리를 점검합니다.

# ── © 2026 DongJu Kim · ollama 설치 흔적 다중소스 상관 점검 (original) · MIT ──
echo "### 1. 시스템 내 ollama 설치 경로 확인"
which ollama 2>/dev/null || echo "ollama not in PATH"
ls -l /usr/bin/ollama /usr/local/bin/ollama 2>/dev/null

echo
echo "### 2. 패키지 설치 로그 확인 (apt/dpkg)"
grep -i ollama /var/log/apt/history.log* 2>/dev/null
grep -i ollama /var/log/apt/term.log* 2>/dev/null
grep -i ollama /var/log/dpkg.log* 2>/dev/null

echo
echo "### 3. 도커 이미지 여부"
docker images 2>/dev/null | grep -i ollama || echo "no docker image named ollama"

echo
echo "### 4. 실행 기록 (auth.log, snoopy/audit)"
grep -i ollama /var/log/auth.log* 2>/dev/null | tail -n 20
if command -v ausearch >/dev/null; then
    ausearch -x ollama 2>/dev/null | tail -n 20
fi

echo
echo "### 5. 사용자별 다운로드 캐시"
for d in /home/*/.ollama /home/*/.cache/ollama; do
  [ -d "$d" ] && echo "Found cache dir: $d (owner=$(stat -c %U $d))"
done

echo
echo "### 6. 최근 실행 계정 히스토리"
for u in /home/*; do
  user=$(basename $u)
  hist="$u/.bash_history"
  [ -f "$hist" ] && grep -i ollama "$hist" && echo "-- from $user's history ($hist)"
done
