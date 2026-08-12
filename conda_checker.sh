#!/bin/bash
#
# conda_checker.sh — 시스템 conda 설치/환경 점검
# Part of: server-monitoring-scripts
#
# Author:    DongJu Kim (@gggg8657)
# Copyright: (c) 2026 DongJu Kim. All rights reserved.
# License:   MIT (see LICENSE)
# Repo:      https://github.com/gggg8657/server-monitoring-scripts
#
set +e
# ── © 2026 DongJu Kim · conda 환경 전수 스캔 + 채널 정책 검사 로직 (original) · MIT ──
# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 로그 함수
log_info() {
    echo -e "${BLUE}ℹ️  $1${NC}"
}

log_warn() {
    echo -e "${YELLOW}⚠️  $1${NC}"
}

log_error() {
    echo -e "${RED}❌ $1${NC}"
}

log_success() {
    echo -e "${GREEN}✅ $1${NC}"
}

# 에러 처리 (set -euo pipefail 제거!)
# set -euo pipefail

# 필수 도구 확인
check_dependencies() {
    log_info "필수 도구 확인 중..."
    
    if ! command -v jq &> /dev/null; then
        log_error "jq가 설치되지 않았습니다. 설치 후 다시 실행하세요."
        exit 1
    fi
    
    if ! command -v find &> /dev/null; then
        log_error "find 명령어를 찾을 수 없습니다."
        exit 1
    fi
    
    log_success "필수 도구 확인 완료"
}

# 초기화
initialize() {
    log_info "Conda 환경 검사 시작"
    
    # 결과 파일 초기화
    echo "# Conda 환경 검사 결과 - $(date)" > warn_envs.txt
    echo "# 문제가 있는 환경 목록" >> warn_envs.txt
    echo "========================================" >> warn_envs.txt
    
    # 통계 파일 초기화
    echo "# Conda 환경 검사 통계 - $(date)" > conda_stats.txt
    echo "========================================" >> conda_stats.txt
    
    # 상세 결과 파일 초기화
    echo "# 상세 패키지 정보 - $(date)" > detailed_report.txt
    echo "========================================" >> detailed_report.txt
}

# 차단된 채널 패턴 (더 포괄적으로)
BLOCKED_PATTERNS=(
    "defaults"
    "pkgs/main"
    "pkgs/r"
    "packages/r"
    "anaconda::"
    "https://repo.anaconda.com"
    "https://conda.anaconda.org/anaconda"
    "anaconda"
    "main"
    "r"
    "conda-forge::anaconda"
    "conda-forge::defaults"
)

# 채널 검사 함수
check_channel() {
    local channel="$1"
    local package="$2"
    local version="$3"
    
    for pattern in "${BLOCKED_PATTERNS[@]}"; do
        if [[ "$channel" == "$pattern" || "$channel" == "$pattern"* ]]; then
            return 0  # 문제 있는 채널
        fi
    done
    return 1  # 정상 채널
}

# JSON 파일 안전하게 읽기
safe_jq() {
    local file="$1"
    local query="$2"
    
    if [[ ! -f "$file" ]]; then
        echo ""
        return
    fi
    
    # 파일 읽기 권한 확인
    if [[ ! -r "$file" ]]; then
        # sudo로 읽기 시도
        sudo jq -r "$query" "$file" 2>/dev/null || echo ""
        return
    fi
    
    # jq 명령어 실행
    jq -r "$query" "$file" 2>/dev/null || echo ""
}

# 환경 정보 추출
extract_env_info() {
    local meta_path="$1"
    local env_path=$(dirname "$meta_path")
    local user=$(echo "$env_path" | cut -d'/' -f3)
    local env_name=$(basename "$env_path")
    
    # 환경 활성화 상태 확인
    local is_active=""
    if [[ "$env_path" == "$CONDA_PREFIX" ]]; then
        is_active=" (활성화됨)"
    fi
    
    echo "$user:$env_name:$env_path:$is_active"
}

# 서버 전체를 빠짐없이 순회하여 모든 conda 환경을 robust하게 검사
scan_all_conda_envs_fullscan() {
    local total_envs=0
    local problematic_envs=0
    local total_packages=0
    local problematic_packages=0

    log_info "서버 전체 파일시스템에서 conda 환경을 검색 중... (시간이 오래 걸릴 수 있습니다)"

    # 절대 경로만 처리하도록 수정
    sudo find / -type d -name "conda-meta" 2>/dev/null | grep "^/" | while read -r meta_path || true; do
        local env_path=$(dirname "$meta_path")
        
        # conda-meta 디렉토리가 실제로 존재하는지 미리 확인
        if [[ ! -d "$meta_path" ]]; then
            continue
        fi
        
        # 소유자 robust 추출
        local user
        user=$(stat -c '%U' "$env_path" 2>/dev/null) || user="unknown"
        local env_name=$(basename "$env_path")
        scan_single_environment "$env_path" "$env_name" "$env_path" "$user" || true
        total_envs=$((total_envs+1))
    done

    # 통계 저장
    {
        echo "총 환경 수: $total_envs"
        echo "문제 환경 수: $problematic_envs"
        echo "총 패키지 수: $total_packages"
        echo "문제 패키지 수: $problematic_packages"
        echo "검사 완료 시간: $(date)"
    } >> conda_stats.txt

    # 요약 출력
    echo -e "\n📊 검사 결과 요약"
    echo "========================================"
    echo "총 Conda 환경: $total_envs"
    echo "문제 환경: $problematic_envs"
    echo "총 패키지: $total_packages"
    echo "문제 패키지: $problematic_packages"

    if [[ $problematic_envs -gt 0 ]]; then
        log_warn "⚠️  $problematic_envs개의 환경에서 문제가 발견되었습니다."
        echo "자세한 내용은 warn_envs.txt를 확인하세요."
    else
        log_success "모든 환경이 정상입니다!"
    fi
}

# scan_single_environment 함수 robust하게
scan_single_environment() {
    local env_path="$1"
    local env_name="$2"
    local conda_root="$3"
    local user="$4"
    local is_active=""
    if [[ -n "${CONDA_PREFIX:-}" && "$env_path" == "$CONDA_PREFIX" ]]; then
        is_active=" (활성화됨)"
    fi

    log_info "검사 중: [$user] $env_name$is_active"
    echo -e "\n🔹 환경: $env_name$is_active" | tee -a detailed_report.txt
    echo "📍 경로: $env_path" | tee -a detailed_report.txt
    echo "👤 사용자: $user" | tee -a detailed_report.txt
    echo "----------------------------------------" | tee -a detailed_report.txt

    local env_has_problems=false
    local env_package_count=0

    # conda-meta 디렉토리 확인
    local meta_path="$env_path/conda-meta"
    if [[ ! -d "$meta_path" ]]; then
        log_warn "conda-meta 디렉토리를 찾을 수 없습니다: $meta_path"
        return
    fi

    log_info "conda-meta 디렉토리 확인됨: $meta_path"
    log_info "JSON 파일 검색 중..."

    local json_files=()
    if [[ -r "$meta_path" ]]; then
        while IFS= read -r -d '' json_file; do
            json_files+=("$json_file")
        done < <(find "$meta_path" -name "*.json" -type f -print0 2>/dev/null)
    else
        while IFS= read -r -d '' json_file; do
            json_files+=("$json_file")
        done < <(sudo find "$meta_path" -name "*.json" -type f -print0 2>/dev/null)
    fi

    log_info "${#json_files[@]}개의 JSON 파일 발견"

    if [[ ${#json_files[@]} -eq 0 ]]; then
        log_warn "패키지 정보를 찾을 수 없습니다: $env_name"
        return
    fi

    printf "%-25s %-15s %-40s %-15s %s\n" "패키지명" "버전" "채널" "빌드" "상태" | tee -a detailed_report.txt
    echo "--------------------------------------------------------------------------------------------------------" | tee -a detailed_report.txt

    for json_file in "${json_files[@]}"; do
        local pkg ver chn build
        pkg=$(safe_jq "$json_file" '.name // empty') || pkg=""
        ver=$(safe_jq "$json_file" '.version // empty') || ver=""
        chn=$(safe_jq "$json_file" '.channel // empty') || chn=""
        build=$(safe_jq "$json_file" '.build // empty') || build=""
        if [[ -n "$pkg" && -n "$chn" ]]; then
            env_package_count=$((env_package_count+1))
            local is_problematic=false
            if check_channel "$chn" "$pkg" "$ver"; then
                is_problematic=true
                local problematic_envs_var=${problematic_envs:-0}
                problematic_envs=$((problematic_envs_var+1))
                env_has_problems=true
            fi
            local status_icon=""
            if [[ "$is_problematic" == true ]]; then
                status_icon="🔴"
            else
                status_icon="🟢"
            fi
            printf "%-25s %-15s %-40s %-15s %s\n" "$pkg" "$ver" "$chn" "$build" "$status_icon" | tee -a detailed_report.txt
        fi
    done

    echo "📦 총 패키지 수: $env_package_count" | tee -a detailed_report.txt

    if [[ "$env_has_problems" == true ]]; then
        echo "$user:$env_name:$env_path" >> warn_envs.txt
        log_warn "문제 발견: [$user] $env_name"
    else
        log_success "정상: [$user] $env_name"
    fi
    echo "" | tee -a detailed_report.txt
}

# 권한 확인
check_permissions() {
    log_info "권한 확인 중..."
    
    # 현재 사용자가 root가 아닌 경우
    if [[ $EUID -ne 0 ]]; then
        log_info "일반 사용자 권한으로 실행 중..."
        
        # sudo 권한이 있는지 확인
        if ! sudo -n true 2>/dev/null; then
            log_warn "sudo 권한이 필요할 수 있습니다."
            log_info "일부 시스템 디렉토리에 접근하기 위해 sudo 비밀번호를 입력해야 할 수 있습니다."
        else
            log_success "sudo 권한 확인됨"
        fi
    else
        log_info "root 권한으로 실행 중..."
    fi
}

# 안전한 파일 읽기 함수 (sudo 필요 시 자동 사용)
safe_read_file() {
    local file="$1"
    
    if [[ -r "$file" ]]; then
        cat "$file"
    else
        sudo cat "$file" 2>/dev/null || echo ""
    fi
}

# 안전한 디렉토리 검색 함수
safe_find() {
    local path="$1"
    local pattern="$2"
    
    # 먼저 일반 권한으로 시도
    if find "$path" -name "$pattern" 2>/dev/null | head -1 | grep -q .; then
        find "$path" -name "$pattern" 2>/dev/null
    else
        # sudo 권한으로 시도
        sudo find "$path" -name "$pattern" 2>/dev/null
    fi
}

# 메인 실행에서 scan_all_conda_envs_fullscan 호출
main() {
    check_dependencies
    check_permissions
    initialize
    scan_all_conda_envs_fullscan
    log_success "검사 완료!"
    echo -e "\n📁 생성된 파일들:"
    echo "  - warn_envs.txt: 문제 환경 목록"
    echo "  - conda_stats.txt: 검사 통계"
    echo "  - detailed_report.txt: 상세 패키지 정보"
}

# 스크립트 실행
main "$@"