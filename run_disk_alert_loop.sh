#!/bin/bash
#
# run_disk_alert_loop.sh — 리소스+디스크 알림 1시간 주기 실행
# Part of: server-monitoring-scripts
#
# Author:    DongJu Kim (@gggg8657)
# Copyright: (c) 2026 DongJu Kim. All rights reserved.
# License:   MIT (see LICENSE)
# Repo:      https://github.com/gggg8657/server-monitoring-scripts
#
# 스크립트 위치 기준으로 실행
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

while true
do
  bash "$DIR/disk_alert_tg.sh" test
  bash "$DIR/resource_monitor.sh"
  sleep 3600
done
