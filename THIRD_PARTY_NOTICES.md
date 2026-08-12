# Third-Party Notices

이 저장소의 코드는 순수 Bash 스크립트이며, 아래 도구들을 **런타임에 외부 프로그램으로 호출(shell-out)**할
뿐 소스/바이너리를 번들하거나 링크하지 않습니다. 따라서 이 도구들의 라이선스(예: GPL)는 이 저장소의
배포 조건에 영향을 주지 않습니다. 아래는 참고용 출처·라이선스 정리입니다. 각 도구를 실제로 설치·배포할 때는
해당 프로젝트의 라이선스가 적용됩니다.

## 필수 도구

| 도구 | 사용 스크립트 | 라이선스 | 성격 |
|------|---------------|----------|------|
| GNU Bash | 전체 | GPL-3.0-or-later | 인터프리터(호출) |
| curl | 알림 스크립트 전체 | curl License (MIT/X 계열) | 외부 실행 |
| GNU coreutils (`df`, `du`, `stat`, `numfmt`) | disk/resource | GPL-3.0-or-later | 외부 실행 |
| procps-ng (`ps`, `top`, `free`) | resource_monitor, audit | GPL-2.0-or-later | 외부 실행 |
| GNU findutils (`find`) | disk_alert | GPL-3.0-or-later | 외부 실행 |
| GNU awk / sed | 전체 | GPL-3.0-or-later | 외부 실행 |
| util-linux (`who`) | watcher | GPL-2.0 계열 | 외부 실행 |

## 선택 도구 (있으면 사용, 없으면 해당 기능만 생략)

| 도구 | 사용 스크립트 | 라이선스 | 비고 |
|------|---------------|----------|------|
| NVIDIA `nvidia-smi` | resource_monitor, audit | Proprietary (NVIDIA Driver EULA) | GPU 없으면 건너뜀 |
| Docker CLI | audit, docker_watcher, check_ollama | Apache-2.0 | |
| jq | docker_watcher | MIT | |
| cosign (Sigstore) | docker_watcher `--cosign` | Apache-2.0 | 이미지 서명 검증 |
| Trivy | docker_watcher `--trivy` | Apache-2.0 | 취약점 스캔 |
| Anaconda/Miniconda (`conda`) | conda_checker | BSD-3-Clause (도구), 배포판 ToS 별도 | |
| auditd / ausearch | check_ollama_install | GPL-2.0 (툴), LGPL (라이브러리) | |
| snoopy (a2o/snoopy) | check_ollama_install (auth.log 경유) | GPL-2.0 | 명령 실행 로거, `/var/log/auth.log`에 기록 |
| dpkg / apt | audit, check_ollama | GPL-2.0 계열 | Debian/Ubuntu |

## 외부 서비스 (코드 아님)

- **Telegram Bot API** — 알림 전송에 사용하는 원격 HTTP 서비스. 코드가 아니라 Telegram ToS가 적용됩니다.
  봇 토큰/채팅 ID는 `.env`로 분리하며 저장소에 포함되지 않습니다.

## 요약

- 이 저장소 자체 코드: **MIT** (`LICENSE` 참조)
- 위 도구들: 각자 라이선스 유지, 런타임 호출이라 카피레프트 전파 없음
- 이 파일은 법률 자문이 아니며, 도구를 재배포·번들할 경우 해당 라이선스를 직접 확인하세요.
