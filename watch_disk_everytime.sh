#!/bin/bash
#
# watch_disk_everytime.sh — 디스크 임계치 초과 폴링 긴급 알림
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


DISK="${DISK:-/}"
THRESHOLD="${THRESHOLD:-80}"
INTERVAL="${INTERVAL:-60}"   # 폴링 주기(초) — 텔레그램 rate limit 방지

while true; do
    USAGE=$(df -h "$DISK" | awk 'NR==2 {gsub("%", "", $5); print $5}')
    if [ "$USAGE" -gt "$THRESHOLD" ]; then
        MESSAGE="🚨[긴급][속보][특보][WARNING]🚨
        디스크 사용량 ${USAGE}% 도달"
        curl -s -X POST https://api.telegram.org/bot${BOT_TOKEN}/sendMessage \
                -d chat_id=${CHAT_ID} \
                -d text="$MESSAGE"
    fi
    sleep "$INTERVAL"
done
