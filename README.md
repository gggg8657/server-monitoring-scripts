<div align="center">

# 🖥️ server-monitoring-scripts

**리눅스 서버 자원·접속 모니터링 + 환경 감사를 위한 경량 Bash 스크립트 모음**

GPU·CPU·RAM·디스크 사용량과 로그인 세션을 관측해 **텔레그램**으로 알리고,
도커/conda/ollama 환경을 감사합니다. 순수 Bash + 표준 CLI 도구만 사용합니다.

![Shell](https://img.shields.io/badge/shell-bash-4EAA25?logo=gnubash&logoColor=white)
![Platform](https://img.shields.io/badge/platform-linux-333?logo=linux&logoColor=white)
![Notify](https://img.shields.io/badge/notify-Telegram-26A5E4?logo=telegram&logoColor=white)
![License](https://img.shields.io/badge/license-MIT-green)

</div>

---

## ✨ 특징

- 🟩 **GPU 관측** — `nvidia-smi` 기반으로 GPU별 점유 프로세스·사용자·명령어 파악
- 📊 **자원 알림** — 상위 CPU/RAM 프로세스, 전체 메모리/CPU 요약을 텔레그램 전송
- 💽 **디스크 경보** — 임계치 초과 시 사용량 TOP5·경로별 분석 전송
- 👤 **접속 감시** — 로그인/로그아웃 세션 변동 실시간 알림
- 🔍 **환경 감사** — 장기 실행 프로세스, 도커 이미지 서명/출처, ollama 흔적 점검
- 📦 **라이선스 컴플라이언스** — Anaconda 상용 채널(`defaults`·`repo.anaconda.com`)에서 설치된 conda 패키지를 전 환경에서 감사
- 🔒 **비밀정보 분리** — 토큰/채팅 ID는 `.env`로만 관리, 저장소에 커밋 안 함

---

> 📖 **처음이라면 [USAGE.md](USAGE.md)** — 텔레그램 봇 연동부터 상시 구동·문제 해결까지 상세 가이드.

## 🚀 빠른 시작

```bash
git clone https://github.com/gggg8657/server-monitoring-scripts.git
cd server-monitoring-scripts

cp .env.example .env      # 값 채우기
chmod +x *.sh

# 1시간 주기 리소스+디스크 알림 (백그라운드)
nohup bash run_disk_alert_loop.sh >/tmp/monitor_loop.log 2>&1 &

# 접속 감시 (백그라운드)
nohup bash watcher.sh >/tmp/watcher.log 2>&1 &
```

### ⚙️ 환경 변수 (`.env`)

| 변수 | 설명 |
|------|------|
| `TELEGRAM_BOT_TOKEN` | 텔레그램 봇 토큰 |
| `TELEGRAM_CHAT_ID`   | 알림 받을 채팅/그룹 ID |
| `THRESHOLD`          | 디스크 경보 임계치 %, 기본 `80` |

---

## 📜 스크립트

### 🔔 실시간 알림 (텔레그램)

| 스크립트 | 하는 일 | 필요 도구 |
|----------|---------|-----------|
| `resource_monitor.sh` | GPU별 점유 프로세스 + 상위 CPU/RAM + 전체 사용량 전송 | `curl` `nvidia-smi` `ps` `free` `top` `sudo` |
| `disk_alert_tg.sh` | 디스크 초과 시 사용량 TOP5·경로 전송 (`test` 인자로 강제 전송) | `curl` `df` `du` `find` `stat` `sudo` |
| `watch_disk_everytime.sh` | 디스크 임계치 초과를 폴링하며 긴급 알림 | `curl` `df` |
| `watcher.sh` | 로그인/로그아웃 세션 변동 알림 | `curl` `who` |
| `run_disk_alert_loop.sh` | 위 리소스+디스크 알림을 1시간 주기로 실행 | ↑ |

### 🧪 환경 감사 (콘솔 출력)

| 스크립트 | 하는 일 | 필요 도구 |
|----------|---------|-----------|
| `audit_gpu_proc_docker.sh` | 장기 실행 프로세스·GPU·도커 컨테이너 감사, CSV 저장 | `ps` `nvidia-smi`* `docker`* `dpkg` |
| `docker_watcher.sh` | 도커 이미지 서명/공식여부/latest 태그 분류·정책 점검 | `docker` `jq`* `cosign`* `trivy`* |
| `conda_checker.sh` | conda 환경 전수 스캔 → Anaconda 상용 채널(`defaults`·`repo.anaconda.com`) 설치 패키지 감사 (라이선스 컴플라이언스) | `conda` `jq` |
| `check_ollama_install.sh` | ollama 설치 흔적·캐시 점검 | `dpkg`/`apt` 로그 `docker` `ausearch`* |
| `ollama_forensics.sh` | 기간 지정 ollama 사용 점검 (`--since --until`) | 시스템 로그 `sudo` |

<sub>`*` 표시는 선택 도구 — 없으면 해당 기능만 건너뜁니다.</sub>

---

## 📦 의존성

| 구분 | 도구 |
|------|------|
| **필수** | `bash` `curl` coreutils(`ps df du find free top who stat`) |
| **GPU** | `nvidia-smi` (없으면 GPU 섹션 비움) |
| **컨테이너** | `docker` |
| **선택** | `jq` `cosign` `trivy` `numfmt` `ausearch` `conda` |

> `sudo`가 필요한 스크립트는 실행 환경의 sudoers 설정에 의존합니다(비밀번호 하드코딩 없음).

---

## 📄 라이선스

- 이 저장소 코드: **MIT** — [`LICENSE`](LICENSE)
- 사용하는 외부 CLI 도구별 라이선스: [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)
  (모두 런타임 호출이라 카피레프트 전파 없음)

## 👤 Author

**DongJu Kim** ([@gggg8657](https://github.com/gggg8657))
