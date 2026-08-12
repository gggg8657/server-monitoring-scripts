# 📖 사용 가이드 (USAGE)

이 문서는 설치 → 텔레그램 연동 → 스크립트별 실행 → 상시 구동(자동화) → 문제 해결까지
가능한 한 자세히 설명합니다. 요약만 필요하면 [README](README.md)를 보세요.

---

## 1. 설치

```bash
git clone https://github.com/gggg8657/server-monitoring-scripts.git
cd server-monitoring-scripts
chmod +x *.sh
```

요구 사항: 리눅스 + `bash` + `curl` + coreutils. 나머지 도구는 [의존성](README.md#-의존성) 참고.

---

## 2. 텔레그램 연동 (⭐ 가장 먼저)

알림 스크립트(`resource_monitor`, `disk_alert_tg`, `watch_disk_everytime`, `watcher`)는
**봇 토큰**과 **채팅 ID** 두 값만 있으면 동작합니다. 아래 3단계면 끝납니다.

### 2-1. 봇 생성 → 토큰 얻기
1. 텔레그램에서 **@BotFather** 를 검색해 대화 시작
2. `/newbot` 입력 → 봇 이름과 사용자명(`_bot`으로 끝나야 함) 지정
3. BotFather가 주는 **토큰**을 복사 (형식: `123456789:AAExxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx`)
   - 이 값이 `.env`의 `TELEGRAM_BOT_TOKEN`

### 2-2. 채팅 ID 얻기
알림을 **어디로** 보낼지 지정하는 값입니다. 개인 DM인지 그룹인지에 따라 다릅니다.

**(A) 개인(1:1)로 받기**
1. 방금 만든 봇과의 대화창에서 아무 메시지나 한 번 전송(예: `hi`)
2. 아래 실행 (`<TOKEN>`을 본인 토큰으로):
   ```bash
   curl -s "https://api.telegram.org/bot<TOKEN>/getUpdates" | grep -o '"chat":{"id":[0-9-]*'
   ```
3. 나온 숫자가 채팅 ID (개인은 양수, 예: `123456789`)

**(B) 그룹으로 받기 (여러 명이 함께 알림 받을 때 권장)**
1. 그룹을 만들고 봇을 **멤버로 초대**
2. 그룹에서 아무 메시지나 전송(또는 봇을 관리자로 승격)
3. 위 `getUpdates` 명령을 다시 실행 → 그룹 ID는 보통 **`-100`으로 시작하는 음수**
   (예: `-1001234567890`)

> 팁: `getUpdates`가 비어 있으면, 봇에게 메시지를 보낸 **직후** 다시 실행하세요.
> 텔레그램은 최근 업데이트만 잠시 보관합니다.

### 2-3. `.env` 작성
```bash
cp .env.example .env
```
`.env`를 열어 채웁니다:
```ini
TELEGRAM_BOT_TOKEN=123456789:AAExxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
TELEGRAM_CHAT_ID=-1001234567890
THRESHOLD=80
```
> ⚠️ `.env`는 `.gitignore`에 등록되어 있어 커밋되지 않습니다. 토큰을 코드/커밋에 넣지 마세요.

### 2-4. 연동 테스트 (1분)
아래 한 줄로 실제로 메시지가 오는지 확인합니다:
```bash
set -a; . ./.env; set +a
curl -s -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
     -d chat_id="${TELEGRAM_CHAT_ID}" -d text="✅ 연동 테스트 성공"
```
텔레그램에 "✅ 연동 테스트 성공"이 오면 준비 완료입니다.
안 오면 [문제 해결](#7-문제-해결)로.

---

## 3. 알림 스크립트

모든 스크립트는 실행 디렉토리의 `.env`를 읽습니다. `cd`로 저장소 폴더에서 실행하세요.

### `resource_monitor.sh` — GPU/CPU/RAM 현황
```bash
sudo bash resource_monitor.sh     # 1회 실행 후 텔레그램 전송
```
- 보내는 내용: GPU별 점유 프로세스(사용자·명령어·메모리), 상위 CPU/RAM 프로세스 TOP5, 전체 메모리/CPU 요약
- `nvidia-smi`가 없으면 GPU 섹션은 "(없음)"으로 나오고 나머지는 정상 동작
- 상위 프로세스 조회에 `sudo`가 필요합니다(다른 사용자 프로세스 포함)

### `disk_alert_tg.sh` — 디스크 상세 분석
```bash
sudo bash disk_alert_tg.sh test   # test = 임계치와 무관하게 항상 상세 리포트 전송
sudo bash disk_alert_tg.sh        # 인자 없으면 THRESHOLD 초과 시에만 요약 전송
```
- `test` 모드: 유저별 사용량 TOP5 + 유저별 주요 경로 TOP3 + 디렉토리 TOP5(소유자 포함)
- 임계치는 `.env`의 `THRESHOLD`(기본 80%)
- 전체 파일시스템 스캔에 `sudo`가 필요합니다

### `watch_disk_everytime.sh` — 디스크 긴급 폴링
```bash
nohup bash watch_disk_everytime.sh >/tmp/disk_watch.log 2>&1 &
```
- `THRESHOLD` 초과를 `INTERVAL`초(기본 60)마다 확인, 초과 시 긴급 알림
- 환경변수로 조정: `DISK=/data THRESHOLD=90 INTERVAL=30 bash watch_disk_everytime.sh`

### `watcher.sh` — 로그인/로그아웃 감시
```bash
nohup bash watcher.sh >/tmp/watcher.log 2>&1 &
```
- `who`를 5초마다 확인해 접속(🟢)/종료(🔴)를 유저·터미널·IP와 함께 알림
- `sudo` 불필요

### `run_disk_alert_loop.sh` — 리소스+디스크 1시간 주기
```bash
nohup bash run_disk_alert_loop.sh >/tmp/monitor_loop.log 2>&1 &
```
- 내부적으로 `disk_alert_tg.sh test` + `resource_monitor.sh`를 1시간(3600초)마다 실행
- `sudo` 없이 백그라운드로 돌리려면, sudoers에 무암호 설정(아래 5-3)을 권장

---

## 4. 감사 스크립트 (텔레그램 없이 콘솔/파일 출력)

```bash
# 프로세스·GPU·도커 감사 → audit_YYYYMMDD_HHMMSS/ 에 CSV + SUMMARY.txt 저장
bash audit_gpu_proc_docker.sh
#   조정: MAX_AGE_SECONDS=3600 bash audit_gpu_proc_docker.sh   # 1시간 이상 실행 프로세스만

# 도커 이미지 서명/출처/태그 분류·정책 점검
bash docker_watcher.sh                 # 표 형태 출력
bash docker_watcher.sh --json          # JSON 출력
bash docker_watcher.sh --cosign --trivy --enforce   # 서명검증+취약점스캔+정책위반 시 exit≠0

# conda 환경 전수 스캔 → Anaconda 상용 채널 사용 패키지 감사 (라이선스 컴플라이언스)
#   서버 내 모든 conda 환경의 설치 패키지 메타데이터를 읽어, defaults/pkgs/main/
#   repo.anaconda.com 등 Anaconda 유료 채널에서 설치된 패키지를 플래그합니다.
#   (conda-forge 등 무료 채널은 통과. sudo 있으면 타 사용자 환경까지 스캔)
sudo bash conda_checker.sh

# ollama 설치 흔적·캐시 점검
bash check_ollama_install.sh

# 기간 지정 ollama 사용 점검
sudo bash ollama_forensics.sh --since=2025-08-01 --until=2025-09-30
```

---

## 5. 상시 구동(자동화)

### 5-1. nohup (가장 간단)
```bash
nohup bash watcher.sh >/tmp/watcher.log 2>&1 &
echo $!            # PID 확인
tail -f /tmp/watcher.log
```
중지:
```bash
pkill -f watcher.sh
```

### 5-2. cron (주기 실행형: 감사·디스크 리포트에 적합)
`crontab -e` 후:
```cron
# 매시 정각 리소스+디스크 리포트
0 * * * * cd /path/to/server-monitoring-scripts && sudo bash disk_alert_tg.sh test && sudo bash resource_monitor.sh
# 매일 새벽 3시 프로세스/도커 감사
0 3 * * * cd /path/to/server-monitoring-scripts && bash audit_gpu_proc_docker.sh
```

### 5-3. systemd (상주형: watcher처럼 계속 도는 것에 적합)
`/etc/systemd/system/login-watcher.service`:
```ini
[Unit]
Description=Login/Logout Telegram watcher
After=network-online.target

[Service]
Type=simple
WorkingDirectory=/path/to/server-monitoring-scripts
ExecStart=/bin/bash /path/to/server-monitoring-scripts/watcher.sh
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```
```bash
sudo systemctl daemon-reload
sudo systemctl enable --now login-watcher
journalctl -u login-watcher -f
```

> **무암호 sudo(선택):** `resource_monitor`/`disk_alert_tg`를 백그라운드/크론에서 암호 입력 없이
> 돌리려면 `visudo`로 특정 명령만 NOPASSWD 허용하세요(전체 허용은 비권장):
> ```
> monitoruser ALL=(root) NOPASSWD: /usr/bin/ps, /usr/bin/find, /usr/bin/du
> ```

---

## 6. 출력 예시 (개념)

- **resource_monitor**: `🟦 GPU:0 | PID:12345 | USER:alice | CMD:python | MEM:22GiB` 형태로 GPU 점유 나열
- **disk_alert_tg test**: `🔸 유저별 사용량 TOP5` + 유저별 경로 + `🔸 디렉토리별(참고)`
- **watcher**: `🟢 접속 시작 / 유저: bob / 터미널: pts/1 / IP: 10.x.x.x`

---

## 7. 문제 해결

| 증상 | 원인 / 해결 |
|------|-------------|
| 테스트 메시지가 안 옴 | 토큰/채팅 ID 오타. (A)는 봇에 먼저 말 걸기, (B)는 봇을 그룹에 초대 후 `getUpdates` 재실행 |
| `chat not found` | `TELEGRAM_CHAT_ID`가 틀림. 그룹은 `-100…` 음수인지 확인 |
| `429 Too Many Requests` | 너무 자주 전송. `INTERVAL`/주기를 늘리세요(폴링 스크립트는 이미 `sleep` 적용) |
| 메시지가 잘림 | 텔레그램 4096자 제한. `resource_monitor`는 4000자로 자동 컷 |
| GPU 섹션 비어 있음 | `nvidia-smi` 미설치/비-GPU 서버. 정상 동작이며 GPU 항목만 생략 |
| `sudo` 암호 프롬프트로 백그라운드 멈춤 | 5-3의 NOPASSWD 설정 또는 크론을 root로 실행 |
| `.env` 값이 안 먹음 | 스크립트를 `.env`가 있는 디렉토리에서 실행했는지 확인(`cd` 후 실행) |

---

## 8. 보안 체크리스트
- [ ] `.env`는 절대 커밋하지 않는다 (`.gitignore`로 이미 제외)
- [ ] 봇 토큰이 유출되면 @BotFather의 `/revoke`로 즉시 재발급
- [ ] `sudo`는 필요한 명령만 NOPASSWD로 최소 허용
- [ ] 알림 그룹에 외부인이 없는지 주기적으로 확인
