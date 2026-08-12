#!/bin/bash
#
# watcher.sh — 로그인/로그아웃 세션 변동 텔레그램 알림
# Part of: server-monitoring-scripts
#
# Author:    DongJu Kim (@gggg8657)
# Copyright: (c) 2026 DongJu Kim. All rights reserved.
# License:   MIT (see LICENSE)
# Repo:      https://github.com/gggg8657/server-monitoring-scripts
#

# 로그인/로그아웃을 폴링해 세션 변동을 텔레그램으로 알립니다.
#
# [필수] .env 예시:
#   TELEGRAM_BOT_TOKEN=123456:ABC-DEF...
#   TELEGRAM_CHAT_ID=-1001234567890
#
# [실행] nohup bash watcher.sh &

set -e

# --- 환경변수 로딩 (.env) ---
ENV_FILE=".env"
if [ -f "$ENV_FILE" ]; then
  export $(grep -v '^#' "$ENV_FILE" | xargs)
else
  echo ".env 파일이 없습니다. TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID를 지정하거나 .env를 생성하세요."
  exit 1
fi

BOT_TOKEN="$TELEGRAM_BOT_TOKEN"
CHAT_ID="$TELEGRAM_CHAT_ID"

# --- 텔레그램 메시지 전송 함수 ---
send_telegram() {
  local MSG="$1"
  curl -s -X POST "https://api.telegram.org/bot${BOT_TOKEN}/sendMessage" \
    -d chat_id="${CHAT_ID}" \
    -d parse_mode="HTML" \
    --data-urlencode "text=${MSG}"
}

# --- 실시간 접속 유저 감지 및 알림 ---
USER_STATE_FILE="/tmp/watcher_loggedin_users"

# ── © 2026 DongJu Kim · who 스냅샷 diff 기반 로그인/로그아웃 감지 (original) · MIT ──
check_logged_in_users() {
  local CUR_USERS
  CUR_USERS=$(who | awk '{print $1 "|" $2 "|" $5}' | sort)
  # who 결과가 비었으면 함수 종료
  if [ -z "$CUR_USERS" ]; then
    return
  fi
  local PREV_USERS=""
  [ -f "$USER_STATE_FILE" ] && PREV_USERS=$(cat "$USER_STATE_FILE")

  # 접속 시작 감지
  for user in $CUR_USERS; do
    if ! grep -qx "$user" <<< "$PREV_USERS"; then
      local uname=$(echo "$user" | cut -d'|' -f1)
      local tty=$(echo "$user" | cut -d'|' -f2)
      local ip=$(echo "$user" | cut -d'|' -f3)
      send_telegram "<b>🟢 접속 시작</b>\n유저: <code>$uname</code>\n터미널: <code>$tty</code>\nIP: <code>$ip</code>"
    fi
  done

  # 접속 종료 감지
  for user in $PREV_USERS; do
    if ! grep -qx "$user" <<< "$CUR_USERS"; then
      local uname=$(echo "$user" | cut -d'|' -f1)
      local tty=$(echo "$user" | cut -d'|' -f2)
      local ip=$(echo "$user" | cut -d'|' -f3)
      send_telegram "<b>🔴 접속 종료</b>\n유저: <code>$uname</code>\n터미널: <code>$tty</code>\nIP: <code>$ip</code>"
    fi
  done

  # 상태 저장
  echo "$CUR_USERS" > "$USER_STATE_FILE"
}

# --- 5초 간격으로 접속 상태 감지 ---
while true; do
  check_logged_in_users
  sleep 5
done
