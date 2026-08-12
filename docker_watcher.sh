#!/usr/bin/env bash
#
# docker_watcher.sh — 도커 이미지 서명/출처/태그 분류·정책 점검
# Part of: server-monitoring-scripts
#
# Author:    DongJu Kim (@gggg8657)
# Copyright: (c) 2026 DongJu Kim. All rights reserved.
# License:   MIT (see LICENSE)
# Repo:      https://github.com/gggg8657/server-monitoring-scripts
#
set -Eeuo pipefail
# classify_docker_assets.sh
# - Usage:
#     ./classify_docker_assets.sh [--json] [--cosign] [--trivy] [--enforce]
# - Requires: docker CLI
# - Optional: jq, cosign, trivy, numfmt

USE_JSON=0
USE_COSIGN=0
USE_TRIVY=0
ENFORCE_POLICIES=0

: "${POLICY_BLOCK_UNSIGNED:=1}"
: "${POLICY_BLOCK_NOT_OFFICIAL:=1}"
: "${POLICY_BLOCK_LATEST:=1}"

for arg in "$@"; do
  case "$arg" in
    --json)    USE_JSON=1 ;;
    --cosign)  USE_COSIGN=1 ;;
    --trivy)   USE_TRIVY=1 ;;
    --enforce) ENFORCE_POLICIES=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

have() { command -v "$1" >/dev/null 2>&1; }
HAVE_JQ=0; have jq && HAVE_JQ=1
HAVE_COSIGN=0; have cosign && HAVE_COSIGN=1
HAVE_TRIVY=0; have trivy && HAVE_TRIVY=1
HAVE_NUMFMT=0; have numfmt && HAVE_NUMFMT=1
HAVE_JOURNALCTL=0; have journalctl && HAVE_JOURNALCTL=1

if (( USE_COSIGN == 1 && HAVE_COSIGN == 0 )); then
  echo "Warning: --cosign requested but 'cosign' not found; signature checks will be 'unknown'." >&2
  USE_COSIGN=0
fi
if (( USE_TRIVY == 1 && HAVE_TRIVY == 0 )); then
  echo "Warning: --trivy requested but 'trivy' not found; trivy scans will be skipped." >&2
  USE_TRIVY=0
fi

repeat() { printf "%${1}s" | tr ' ' "${2:--}"; }

# ── © 2026 DongJu Kim · 도커 이미지 ref 파싱·출처 분류·설치자 추적 로직 (original) · MIT ──
parse_ref() {
  local ref="$1"
  local digest tag nsrepo registry
  if [[ "$ref" == *"@"* ]]; then
    digest="${ref##*@}"
    ref="${ref%%@*}"
  else
    digest=""
  fi
  if [[ "$ref" == *":"* && "$ref" != *"/"* ]]; then
    tag="${ref##*:}"
    nsrepo="${ref%:*}"
  else
    if [[ "$ref" == *":"* && "${ref##*/}" == *:* ]]; then
      tag="${ref##*:}"
      nsrepo="${ref%:*}"
    else
      tag=""
      nsrepo="$ref"
    fi
  fi
  if [[ "$nsrepo" == */* && ( "${nsrepo%%/*}" == "localhost" || "${nsrepo%%/*}" == *.* || "${nsrepo%%/*}" == *:* ) ]]; then
    registry="${nsrepo%%/*}"
    nsrepo="${nsrepo#*/}"
  else
    registry="docker.io"
    if [[ "$nsrepo" != */* ]]; then
      nsrepo="library/${nsrepo}"
    fi
  fi
  printf "%s|%s|%s|%s" "$registry" "$nsrepo" "$tag" "$digest"
}

classify_source() {
  local registry="$1" nsrepo="$2" repodigests="$3"
  if [[ -z "${repodigests:-}" || "$repodigests" == "null" ]]; then
    echo "local-build"; return
  fi
  local ns="${nsrepo%%/*}"
  case "$registry" in
    docker.io)
      if [[ "$nsrepo" == library/* ]]; then
        echo "official"
      else
        echo "dockerhub-$ns"
      fi
      ;;
    ghcr.io)  echo "ghcr-$ns" ;;
    gcr.io|*.gcr.io) echo "gcr-$ns" ;;
    registry.k8s.io) echo "k8sio-$ns" ;;
    quay.io)  echo "quay-$ns" ;;
    nvcr.io|nvidia.ngc|ngc.nvidia.com|nvcr.io/*) echo "ngc-$ns" ;;
    *)        echo "private-$registry-$ns" ;;
  esac
}

image_risks() {
  local tag="$1" digest="$2"
  local notes=()
  [[ -z "$tag" || "$tag" == "latest" ]] && notes+=("tag=latest_or_missing")
  [[ -z "$digest" ]] && notes+=("no_digest")
  ((${#notes[@]})) && printf "%s" "$(IFS=,; echo "${notes[*]}")" || printf "-"
}

check_signature() {
  local ref="$1" digest="$2"
  if [[ -z "$digest" ]]; then echo "unknown"; return; fi
  if (( USE_COSIGN == 1 && HAVE_COSIGN == 1 )); then
    if cosign verify --certificate-identity-regexp '.*' --certificate-oidc-issuer-regexp '.*' "${ref}@${digest}" >/dev/null 2>&1; then
      echo "signed"
    else
      echo "unsigned"
    fi
  else
    echo "unknown"
  fi
}

container_risks() {
  local inspect_json="$1"
  local notes=()
  local priv netmode pidmode ipcmode
  priv="$(echo "$inspect_json" | jq -r '.[0].HostConfig.Privileged' 2>/dev/null || echo "false")"
  [[ "$priv" == "true" ]] && notes+=("privileged")
  netmode="$(echo "$inspect_json" | jq -r '.[0].HostConfig.NetworkMode' 2>/dev/null || echo "")"
  [[ "$netmode" == "host" ]] && notes+=("host_net")
  pidmode="$(echo "$inspect_json" | jq -r '.[0].HostConfig.PidMode' 2>/dev/null || echo "")"
  ipcmode="$(echo "$inspect_json" | jq -r '.[0].HostConfig.IpcMode' 2>/dev/null || echo "")"
  [[ "$pidmode" == "host" ]] && notes+=("host_pid")
  [[ "$ipcmode" == "host" ]] && notes+=("host_ipc")
  local binds_count bind_list
  binds_count="$(echo "$inspect_json" | jq -r '.[0].HostConfig.Binds | length' 2>/dev/null || echo "0")"
  if [[ "$binds_count" =~ ^[0-9]+$ ]] && (( binds_count > 0 )); then
    bind_list="$(echo "$inspect_json" | jq -r '.[0].HostConfig.Binds[]?' 2>/dev/null | head -n 5 | tr '\n' ';' )"
    [[ -n "$bind_list" ]] && bind_list="${bind_list%;}"
    echo "$inspect_json" | jq -r '.[0].HostConfig.Binds[]?' 2>/dev/null | grep -q ':/var/run/docker.sock' && notes+=("docker_sock_mount")
    notes+=("binds=${binds_count}:${bind_list}")
  fi
  ((${#notes[@]})) && printf "%s" "$(IFS=,; echo "${notes[*]}")" || printf "-"
}

# --- NEW: 이미지 설치(풀/빌드/로드) 주체 추정 ---
find_image_installer() {
  local repo="$1" tag="$2" iid="$3" created="$4"

  # 정규식 패턴 구성: <repo>(:<tag>)?  (tag 없으면 아무 태그나 허용)
  local image_pat
  if [[ -n "$tag" ]]; then
    image_pat="${repo}(:${tag})?"
  else
    image_pat="${repo}(:[[:alnum:]._+-]+)?"
  fi

  # 1) snoopy/audit가 남긴 쉘 커맨드 로그에서 유저 찾기
  local files=(/var/log/auth.log /var/log/secure)
  local hit user ts
  for f in "${files[@]}"; do
    [[ -r "$f" ]] || continue
    hit="$(grep -E 'snoopy.*(docker|podman).*(pull|run|build|load|import)' "$f" 2>/dev/null \
          | grep -E "$image_pat" 2>/dev/null | tail -n 1 || true)"
    if [[ -n "$hit" ]]; then
      user="$(echo "$hit" | grep -oP 'login:\K[^ ]+' || true)"
      ts="$(echo "$hit" | awk '{print $1" "$2" "$3}' 2>/dev/null)"
      [[ -n "$user" ]] && { echo "${user} via shell @ ${ts}"; return; }
    fi
  done

  # 2) dockerd journal 로그에서 풀 타임 추정(사용자 정보는 없음)
  if (( HAVE_JOURNALCTL == 1 )); then
    local since_arg=()
    if [[ -n "$created" && "$created" != "-" ]]; then
      since_arg=(--since "$(echo "$created" | cut -c1-19)")
    fi
    hit="$(journalctl -u docker --no-pager "${since_arg[@]}" 2>/dev/null \
           | grep -E '(Downloaded newer image for|Pulling from|Image sha256:)' 2>/dev/null \
           | grep -E "$image_pat" 2>/dev/null | tail -n 1 || true)"
    if [[ -n "$hit" ]]; then
      ts="$(echo "$hit" | awk '{print $1" "$2" "$3}' 2>/dev/null)"
      echo "dockerd @ ${ts}"; return
    fi
  fi

  # 3) 이미지 라벨의 authors
  if (( HAVE_JQ == 1 )); then
    local authors
    authors="$(docker image inspect "$iid" 2>/dev/null \
               | jq -r '.[0].Config.Labels["org.opencontainers.image.authors"] // empty')"
    [[ -n "$authors" ]] && { echo "author:${authors} (label)"; return; }
  fi

  echo "unknown"
}

trivy_summary() {
  local image_ref="$1"
  if (( USE_TRIVY == 0 || HAVE_TRIVY == 0 )); then echo "{}"; return; fi
  if have timeout; then
    timeout 600 trivy image --quiet --format json --severity CRITICAL,HIGH "$image_ref" 2>/dev/null || true
  else
    trivy image --quiet --format json --severity CRITICAL,HIGH "$image_ref" 2>/dev/null || true
  fi
}

mapfile -t IMAGE_LINES < <(docker images --digests --format '{{.Repository}}:{{.Tag}}|{{.Digest}}|{{.ID}}' 2>/dev/null || true)

IMAGES_OUT="[]"
declare -a VIOLATIONS=()

for line in "${IMAGE_LINES[@]}"; do
  IFS='|' read -r repotag digest iid <<<"$line"
  repo="${repotag%:*}"
  tag="${repotag##*:}"
  [[ "$tag" == "<none>" ]] && tag=""
  [[ "$repo" == "<none>" ]] && repo="$iid"

  parsed="$(parse_ref "${repo}:${tag}")"
  IFS='|' read -r registry nsrepo ptag pdigest <<<"$parsed"
  [[ -n "$pdigest" ]] && digest="$pdigest"

  im_inspect="$(docker image inspect "$iid" 2>/dev/null || true)"
  repodigests="$(echo "$im_inspect" | jq -r '.[0].RepoDigests | join(",")' 2>/dev/null || true || true)"
  created="$(echo "$im_inspect" | jq -r '.[0].Created' 2>/dev/null || echo "")"
  size_b="$(echo "$im_inspect" | jq -r '.[0].Size' 2>/dev/null || echo "")"
  if [[ "$HAVE_NUMFMT" -eq 1 && "$size_b" =~ ^[0-9]+$ ]]; then
    size_h="$(numfmt --to=iec --suffix=B "$size_b" 2>/dev/null || echo "$size_b")"
  else
    size_h="${size_b:--}"
  fi

  source_class="$(classify_source "$registry" "$nsrepo" "$repodigests")"
  sign_status="$(check_signature "${registry}/${nsrepo}" "$digest")"
  risks="$(image_risks "$tag" "$digest")"
  installer="$(find_image_installer "$repo" "$tag" "$iid" "$created")"

  trivy_info="{}"
  if (( USE_TRIVY == 1 && HAVE_TRIVY == 1 )); then
    full_ref="${registry}/${nsrepo}"; (( ${#digest} )) && full_ref="${full_ref}@${digest}"
    raw_trivy="$(trivy_summary "$full_ref")"
    if [[ -n "$raw_trivy" && "$raw_trivy" != "{}" && "$HAVE_JQ" -eq 1 ]]; then
      crit_count="$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL")] | length' <<<"$raw_trivy" 2>/dev/null || echo 0)"
      high_count="$(jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="HIGH")] | length' <<<"$raw_trivy" 2>/dev/null || echo 0)"
      trivy_info="{\"CRITICAL\":$crit_count,\"HIGH\":$high_count}"
    else
      trivy_info="{}"
    fi
  fi

  if (( USE_JSON == 1 )); then
    IMAGES_OUT=$(jq -c \
      --arg repo "$repo" --arg tag "$tag" --arg id "$iid" \
      --arg registry "$registry" --arg nsrepo "$nsrepo" --arg digest "$digest" \
      --arg source "$source_class" --arg signature "$sign_status" --arg risks "$risks" \
      --arg created "$created" --arg size "$size_h" --arg installed_by "$installer" \
      --argjson trivy "$(jq -n --argjson obj "$(jq -r 'if type=="object" then . else {} end' <<<"${trivy_info}" 2>/dev/null || echo '{}')" '$obj' 2>/dev/null || echo '{}')" \
      '. + [{type:"image", repo:$repo, tag:$tag, id:$id, registry:$registry, nsrepo:$nsrepo, digest:$digest, source:$source, signature:$signature, risks:$risks, created:$created, size:$size, installed_by:$installed_by, trivy:$trivy}]' \
      <<<"$IMAGES_OUT")
  else
    printf "%-6s | %-44s | %-14s | %-8s | %-14s | %-9s | %-10s | %-24s | %-22s | %s\n" \
      "IMAGE" "${repo}" "${tag:-<none>}" "${size_h}" "${source_class}" "${sign_status}" "${created:0:10}" "${digest:0:23}" "${installer:0:22}" "${risks}"
    if [[ "$trivy_info" != "{}" && "$HAVE_JQ" -eq 1 ]]; then
      tcrit="$(jq -r '.CRITICAL // 0' <<<"$trivy_info")"
      thigh="$(jq -r '.HIGH // 0' <<<"$trivy_info")"
      printf "       Trivy -> CRITICAL=%s HIGH=%s\n" "$tcrit" "$thigh"
    fi
  fi

  if (( POLICY_BLOCK_UNSIGNED == 1 )); then
    if [[ "$sign_status" != "signed" ]]; then
      VIOLATIONS+=("image:${repo}:${tag:-<none>} -> unsigned")
    fi
  fi
  if (( POLICY_BLOCK_NOT_OFFICIAL == 1 )); then
    if [[ "$source_class" != "official" ]]; then
      VIOLATIONS+=("image:${repo}:${tag:-<none>} -> source=${source_class}")
    fi
  fi
  if (( POLICY_BLOCK_LATEST == 1 )); then
    if [[ -z "$tag" || "$tag" == "latest" ]]; then
      VIOLATIONS+=("image:${repo}:${tag:-<none>} -> tag_latest_or_missing")
    fi
  fi
done

if (( USE_JSON == 0 )); then
  repeat 165 "="; echo
fi

mapfile -t CTR_IDS < <(docker ps -a -q 2>/dev/null || true)
CONTAINERS_OUT="[]"

for cid in "${CTR_IDS[@]}"; do
  inspect="$(docker inspect "$cid" 2>/dev/null || true)"
  name="$(echo "$inspect" | jq -r '.[0].Name' 2>/dev/null | sed 's#^/##' || echo "$cid")"
  image_ref="$(echo "$inspect" | jq -r '.[0].Config.Image' 2>/dev/null || echo "")"
  image_id="$(echo "$inspect" | jq -r '.[0].Image' 2>/dev/null || echo "")"
  state="$(echo "$inspect" | jq -r '.[0].State.Status' 2>/dev/null || echo "")"

  parsed="$(parse_ref "$image_ref")"
  IFS='|' read -r registry nsrepo tag digest <<<"$parsed"

  found_iid="$(docker images --format '{{.Repository}}:{{.Tag}} {{.ID}}' 2>/dev/null | awk -vimg="$image_ref" '$1==img{print $2;exit}')"
  if [[ -n "$found_iid" ]]; then
    im_inspect="$(docker image inspect "$found_iid" 2>/dev/null || true)"
    repodigests="$(echo "$im_inspect" | jq -r '.[0].RepoDigests | join(",")' 2>/dev/null || true || true)"
    created="$(echo "$im_inspect" | jq -r '.[0].Created' 2>/dev/null || echo "")"
    size_b="$(echo "$im_inspect" | jq -r '.[0].Size' 2>/dev/null || echo "")"
    size_h="$( [[ "$HAVE_NUMFMT" -eq 1 && "$size_b" =~ ^[0-9]+$ ]] && numfmt --to=iec --suffix=B "$size_b" 2>/dev/null || echo "${size_b:--}" )"
    source_class="$(classify_source "$registry" "$nsrepo" "$repodigests")"
    sign_status="$(check_signature "${registry}/${nsrepo}" "$digest")"
  else
    source_class="$(classify_source "$registry" "$nsrepo" "")"
    sign_status="unknown"
    created="-"
    size_h="-"
  fi

  risks="$(container_risks "$inspect")"

  if (( USE_JSON == 1 )); then
    CONTAINERS_OUT=$(jq -c \
      --arg id "$cid" --arg name "$name" --arg image "$image_ref" --arg image_id "$image_id" \
      --arg state "$state" --arg registry "$registry" --arg nsrepo "$nsrepo" --arg tag "$tag" --arg digest "$digest" \
      --arg source "$source_class" --arg signature "$sign_status" --arg risks "$risks" --arg created "$created" --arg size "$size_h" \
      '. + [{type:"container", id:$id, name:$name, image:$image, image_id:$image_id, state:$state, registry:$registry, nsrepo:$nsrepo, tag:$tag, digest:$digest, source:$source, signature:$signature, risks:$risks, created:$created, size:$size}]' \
      <<<"$CONTAINERS_OUT")
  else
    printf "%-6s | %-20s | %-48s | %-12s | %-14s | %-9s | %s\n" \
      "CTR" "${name}" "${image_ref}" "${state}" "${source_class}" "${sign_status}" "${risks}"
  fi

  # --- 정책 검사 ---
  if (( POLICY_BLOCK_UNSIGNED == 1 )) && [[ "$sign_status" != "signed" ]]; then
    VIOLATIONS+=("container:${name} -> image_unsigned")
  fi
  if (( POLICY_BLOCK_NOT_OFFICIAL == 1 )) && [[ "$source_class" != "official" ]]; then
    VIOLATIONS+=("container:${name} -> image_not_official:${source_class}")
  fi
done

if (( USE_JSON == 1 )); then
  vio_json="[]"
  for v in "${VIOLATIONS[@]:-}"; do
    vio_json=$(jq -c --arg v "$v" '. + [$v]' <<<"$vio_json")
  done
  jq -n --argjson imgs "$IMAGES_OUT" --argjson ctrs "$CONTAINERS_OUT" --argjson vio "$vio_json" \
    '{images:$imgs, containers:$ctrs, violations:$vio}'
else
  echo
  echo "Legend:"
  echo "  source: official(Docker Official), dockerhub-<ns>, ghcr-<ns>, gcr-<ns>, ngc-<ns>, quay-<ns>, private-<registry>-<ns>, local-build"
  echo "  signature: signed(cosign OK) | unsigned(cosign fail) | unknown(not checked)"
  echo "  risks(image): tag=latest_or_missing, no_digest"
  echo "  risks(container): privileged, host_net, host_pid, host_ipc, docker_sock_mount, binds=N:paths"
  echo
  if (( USE_COSIGN == 1 && HAVE_COSIGN == 0 )); then
    echo "Note: --cosign specified but cosign not installed; signature checks disabled." >&2
  fi
  if (( USE_TRIVY == 1 && HAVE_TRIVY == 0 )); then
    echo "Note: --trivy specified but trivy not installed; trivy scans disabled." >&2
  fi
  if (( ENFORCE_POLICIES == 1 )); then
    echo "Policy enforcement is ON. Blocking rules:"
    echo "  - block unsigned images: ${POLICY_BLOCK_UNSIGNED}"
    echo "  - block non-official images: ${POLICY_BLOCK_NOT_OFFICIAL}"
    echo "  - block latest/missing tags: ${POLICY_BLOCK_LATEST}"
    echo
  fi

  if ((${#VIOLATIONS[@]})); then
    echo "Policy Violations detected (${#VIOLATIONS[@]}):"
    for v in "${VIOLATIONS[@]}"; do
      echo "  - $v"
    done
  else
    echo "No policy violations detected."
  fi
fi

if (( ENFORCE_POLICIES == 1 )) && ((${#VIOLATIONS[@]})); then
  echo >&2
  echo "ENFORCEMENT: Images/containers violate policy; failing." >&2
  exit 2
fi

exit 0
