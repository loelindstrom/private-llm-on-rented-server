#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$ROOT_DIR/bin:$PATH"
CONFIG_FILE="${AI_CONFIG:-$ROOT_DIR/config/local.env}"
STATE_DIR="$ROOT_DIR/state"
RUNPOD_HOME_DIR="$ROOT_DIR/.runpod-home"
VAST_CONFIG_DIR="$ROOT_DIR/.vast-config"
VAST_CACHE_DIR="$ROOT_DIR/.vast-cache"
TUNNEL_PID_FILE="$STATE_DIR/tunnel.pid"
TUNNEL_SOCKET_FILE="$STATE_DIR/tunnel.sock"
SSH_TARGET_FILE="$STATE_DIR/ssh-target"
SSH_PORT_FILE="$STATE_DIR/ssh-port"
SSH_IDENTITY_FILE_STATE="$STATE_DIR/ssh-identity-file"
RUNPOD_POD_ID_FILE="$STATE_DIR/runpod-pod-id"
RUNPOD_TEMPLATE_ID_FILE="$STATE_DIR/runpod-template-id"
VAST_INSTANCE_ID_FILE="$STATE_DIR/vast-instance-id"
VAST_TEMPLATE_HASH_FILE="$STATE_DIR/vast-template-hash"

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

parse_common_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --config)
        [[ $# -ge 2 ]] || die "--config requires a path"
        CONFIG_FILE="$2"
        shift 2
        ;;
      --config=*)
        CONFIG_FILE="${1#--config=}"
        shift
        ;;
      --profile)
        [[ $# -ge 2 ]] || die "--profile requires a name"
        CONFIG_FILE="$ROOT_DIR/config/$2.env"
        shift 2
        ;;
      --profile=*)
        CONFIG_FILE="$ROOT_DIR/config/${1#--profile=}.env"
        shift
        ;;
      --)
        shift
        break
        ;;
      *)
        break
        ;;
    esac
  done
  REMAINING_ARGS=("$@")
}

need_command() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

need_runpodctl() {
  [[ -x "$ROOT_DIR/bin/runpodctl" ]] || need_command runpodctl
}

runpodctl_cmd() {
  need_runpodctl
  mkdir -p "$RUNPOD_HOME_DIR"
  HOME="$RUNPOD_HOME_DIR" runpodctl "$@"
}

need_vastai() {
  [[ -x "$ROOT_DIR/bin/vastai" ]] || need_command vastai
}

vastai_cmd() {
  need_vastai
  mkdir -p "$VAST_CONFIG_DIR" "$VAST_CACHE_DIR"
  XDG_CONFIG_HOME="$VAST_CONFIG_DIR" XDG_CACHE_HOME="$VAST_CACHE_DIR" vastai "$@"
}

load_config() {
  [[ -f "$CONFIG_FILE" ]] || die "missing $CONFIG_FILE; copy config/example.env first"
  # shellcheck disable=SC1090
  set -a
  source "$CONFIG_FILE"
  set +a

  LOCAL_OLLAMA_PORT="${LOCAL_OLLAMA_PORT:-11434}"
  LOCAL_OLLAMA_BIND_HOST="${LOCAL_OLLAMA_BIND_HOST:-127.0.0.1}"
  OLLAMA_MODEL="${OLLAMA_MODEL:-llama3.1:8b}"
  CLOUD_MODE="${CLOUD_MODE:-manual-ssh}"
  SSH_PORT="${SSH_PORT:-22}"
  RUNPOD_TEMPLATE_NAME="${RUNPOD_TEMPLATE_NAME:-private-ai-ollama}"
  RUNPOD_POD_NAME="${RUNPOD_POD_NAME:-private-ai-ollama}"
  RUNPOD_GPU_ID="${RUNPOD_GPU_ID:-NVIDIA GeForce RTX 4090}"
  RUNPOD_GPU_COUNT="${RUNPOD_GPU_COUNT:-1}"
  RUNPOD_CLOUD_TYPE="${RUNPOD_CLOUD_TYPE:-SECURE}"
  RUNPOD_CONTAINER_DISK_GB="${RUNPOD_CONTAINER_DISK_GB:-20}"
  RUNPOD_VOLUME_GB="${RUNPOD_VOLUME_GB:-100}"
  RUNPOD_VOLUME_MOUNT_PATH="${RUNPOD_VOLUME_MOUNT_PATH:-/root/.ollama}"
  RUNPOD_IMAGE="${RUNPOD_IMAGE:-ollama/ollama:latest}"
  RUNPOD_MIN_CUDA_VERSION="${RUNPOD_MIN_CUDA_VERSION:-}"
  RUNPOD_PORTS="${RUNPOD_PORTS:-22/tcp}"
  if [[ -z "${RUNPOD_ENV:-}" ]]; then
    RUNPOD_ENV='{"OLLAMA_FLASH_ATTENTION":"1", "OLLAMA_NUM_PARALLEL":"1", "OLLAMA_MAX_LOADED_MODELS":"1"}'
  fi
  RUNPOD_START_TIMEOUT_SECONDS="${RUNPOD_START_TIMEOUT_SECONDS:-300}"
  RUNPOD_AUTO_TERMINATE_HOURS="${RUNPOD_AUTO_TERMINATE_HOURS:-8}"

  VAST_LABEL="${VAST_LABEL:-private-ai-ollama}"
  VAST_IMAGE="${VAST_IMAGE:-vastai/ollama:0.30.8}"
  VAST_DISK_GB="${VAST_DISK_GB:-100}"
  VAST_OFFER_ID="${VAST_OFFER_ID:-}"
  VAST_SEARCH_QUERY="${VAST_SEARCH_QUERY:-gpu_name=RTX_4090 num_gpus=1 rentable=true verified=true direct_port_count>=1 inet_down>=200 cuda_vers>=12.4 disk_space>=100}"
  VAST_SEARCH_ORDER="${VAST_SEARCH_ORDER:-dlperf_usd-}"
  VAST_SEARCH_LIMIT="${VAST_SEARCH_LIMIT:-5}"
  VAST_ENV="${VAST_ENV:--e OLLAMA_FLASH_ATTENTION=1 -e OLLAMA_NUM_PARALLEL=1 -e OLLAMA_MAX_LOADED_MODELS=1}"
  VAST_ONSTART_CMD="${VAST_ONSTART_CMD:-$(vast_default_onstart_cmd)}"
  VAST_TEMPLATE_NAME="${VAST_TEMPLATE_NAME:-private-ai-ollama}"
  VAST_TEMPLATE_HASH="${VAST_TEMPLATE_HASH:-}"
  VAST_USE_TEMPLATE="${VAST_USE_TEMPLATE:-0}"
  VAST_SSH_PUBLIC_KEY="${VAST_SSH_PUBLIC_KEY:-$HOME/.ssh/id_ed25519.pub}"
  VAST_START_TIMEOUT_SECONDS="${VAST_START_TIMEOUT_SECONDS:-600}"
}

ssh_base_args() {
  local known_hosts="$STATE_DIR/known_hosts"
  local args=(
    -p "$SSH_PORT"
    -o ExitOnForwardFailure=yes
    -o ServerAliveInterval=30
    -o ServerAliveCountMax=3
    -o ConnectTimeout=10
    -o StrictHostKeyChecking=accept-new
    -o UserKnownHostsFile="$known_hosts"
  )
  if [[ -n "${SSH_IDENTITY_FILE:-}" ]]; then
    args+=(-i "${SSH_IDENTITY_FILE/#\~/$HOME}")
  fi
  printf '%q ' "${args[@]}"
}

remote_ssh() {
  local args
  args="$(ssh_base_args)"
  # shellcheck disable=SC2086
  ssh $args "$SSH_TARGET" "$@"
}

ensure_state_dir() {
  mkdir -p "$STATE_DIR"
}

json_first_field() {
  local json="$1"
  shift
  local filter
  filter="$(printf '.%s? // ' "$@")empty"
  printf '%s\n' "$json" | jq -r "$filter" 2>/dev/null | head -n 1
}

parse_runpod_id() {
  local json="$1"
  shift
  json_first_field "$json" "$@"
}

parse_vast_id() {
  local output="$1"

  printf '%s\n' "$output" | jq -r '.new_contract? // .id? // .instance?.id? // empty' 2>/dev/null | head -n 1
}

parse_vast_template_hash() {
  local output="$1"

  printf '%s\n' "$output" | jq -r '.template?.hash_id? // .hash_id? // empty' 2>/dev/null | head -n 1
}

parse_vast_offer_id() {
  local output="$1"

  printf '%s\n' "$output" | jq -r '
    if type == "array" then
      .[0]
    else
      (.offers?[0] // .results?[0] // .items?[0] // .)
    end
    | .id? // .ask_contract_id? // .contract_id? // empty
  ' 2>/dev/null | head -n 1
}

find_runpod_template_id_by_name() {
  local json="$1"
  local name="$2"

  printf '%s\n' "$json" | jq -r --arg name "$name" '
    [
      .. | objects
      | select((.name? // .templateName?) == $name)
      | (.id? // .templateId? // .template_id?)
      | select(. != null)
    ]
    | first // empty
  ' 2>/dev/null
}

future_utc_timestamp() {
  local hours="$1"
  if date -u -d "+${hours} hours" '+%Y-%m-%dT%H:%M:%SZ' >/dev/null 2>&1; then
    date -u -d "+${hours} hours" '+%Y-%m-%dT%H:%M:%SZ'
  elif date -u -v+"${hours}"H '+%Y-%m-%dT%H:%M:%SZ' >/dev/null 2>&1; then
    date -u -v+"${hours}"H '+%Y-%m-%dT%H:%M:%SZ'
  else
    return 1
  fi
}

vast_default_onstart_cmd() {
  printf '%s\n' '(for i in $(seq 1 180); do if [ -e /root/.ssh/authorized_keys ]; then chown root:root /root/.ssh /root/.ssh/authorized_keys 2>/dev/null || true; chmod 700 /root/.ssh 2>/dev/null || true; chmod 600 /root/.ssh/authorized_keys 2>/dev/null || true; fi; sleep 1; done) >/tmp/vast-ssh-perms.log 2>&1 &'
}

remote_start_timeout_seconds() {
  if [[ "${CLOUD_MODE:-}" == "vastai" ]]; then
    printf '%s\n' "$VAST_START_TIMEOUT_SECONDS"
  else
    printf '%s\n' "$RUNPOD_START_TIMEOUT_SECONDS"
  fi
}

parse_runpod_ssh_info() {
  local info="$1"

  SSH_TARGET="$(printf '%s\n' "$info" | grep -Eo '[[:alnum:]_.-]+@[[:alnum:]_.-]+' | head -n 1 || true)"
  SSH_PORT="$(printf '%s\n' "$info" | grep -Eo -- '-p[ =]+[0-9]+|--port[ =]+[0-9]+' | head -n 1 | grep -Eo '[0-9]+' || true)"
  SSH_IDENTITY_FILE="$(printf '%s\n' "$info" | grep -Eo -- '-i[ =]+[^ ]+' | head -n 1 | sed -E 's/^-i[ =]+//' || true)"

  [[ -n "$SSH_TARGET" ]] || die "could not parse SSH target from runpodctl output: $info"
  [[ -n "$SSH_PORT" ]] || die "could not parse SSH port from runpodctl output: $info"
}

wait_for_runpod_ssh() {
  local pod_id="$1"
  local deadline=$((SECONDS + RUNPOD_START_TIMEOUT_SECONDS))
  local info=""

  while (( SECONDS < deadline )); do
    info="$(runpodctl_cmd ssh info "$pod_id" 2>/dev/null || true)"
    if printf '%s\n' "$info" | grep -Eq '[[:alnum:]_.-]+@[[:alnum:]_.-]+'; then
      parse_runpod_ssh_info "$info"
      return 0
    fi
    sleep 10
  done

  die "timed out waiting for SSH info for RunPod pod $pod_id"
}

parse_vast_ssh_info() {
  local info="$1"
  local parsed=""

  parsed="$(printf '%s\n' "$info" | sed -nE 's#.*ssh://([^@ ]+@[^: /]+):([0-9]+).*#\1 \2#p' | head -n 1)"
  if [[ -n "$parsed" ]]; then
    SSH_TARGET="${parsed% *}"
    SSH_PORT="${parsed##* }"
  else
    SSH_TARGET="$(printf '%s\n' "$info" | grep -Eo '[[:alnum:]_.-]+@[[:alnum:]_.-]+' | head -n 1 || true)"
    SSH_PORT="$(printf '%s\n' "$info" | grep -Eo -- '-p[ =]+[0-9]+|--port[ =]+[0-9]+' | head -n 1 | grep -Eo '[0-9]+' || true)"
  fi

  [[ -n "$SSH_TARGET" ]] || die "could not parse SSH target from vastai output: $info"
  [[ -n "$SSH_PORT" ]] || die "could not parse SSH port from vastai output: $info"
}

parse_vast_direct_ssh_info() {
  local info="$1"
  local host port

  host="$(printf '%s\n' "$info" | jq -r '.public_ipaddr? // empty' 2>/dev/null | head -n 1)"
  port="$(printf '%s\n' "$info" | jq -r '.ports?["22/tcp"]?[0]?.HostPort // empty' 2>/dev/null | head -n 1)"

  if [[ -n "$host" && -n "$port" ]]; then
    SSH_TARGET="root@$host"
    SSH_PORT="$port"
    return 0
  fi

  return 1
}

vast_attach_ssh_key() {
  local instance_id="$1"

  [[ -n "${VAST_SSH_PUBLIC_KEY:-}" ]] || return 0
  [[ -f "${VAST_SSH_PUBLIC_KEY/#\~/$HOME}" ]] || return 0

  printf 'attaching SSH public key to Vast.ai instance %s...\n' "$instance_id"
  vastai_cmd attach ssh "$instance_id" "${VAST_SSH_PUBLIC_KEY/#\~/$HOME}" --raw >/dev/null || true
}

select_vast_offer_id() {
  if [[ -n "$VAST_OFFER_ID" ]]; then
    printf '%s\n' "$VAST_OFFER_ID"
    return 0
  fi

  local output offer_id
  printf 'searching Vast.ai offers: %s\n' "$VAST_SEARCH_QUERY" >&2
  output="$(vastai_cmd search offers "$VAST_SEARCH_QUERY" --storage "$VAST_DISK_GB" --limit "$VAST_SEARCH_LIMIT" -o "$VAST_SEARCH_ORDER" --raw)"
  printf '%s\n' "$output" >&2

  offer_id="$(parse_vast_offer_id "$output")"
  [[ -n "$offer_id" ]] || die "could not find a Vast offer id in search output"
  printf '%s\n' "$offer_id"
}

wait_for_vast_instance_running() {
  local instance_id="$1"
  local deadline=$((SECONDS + VAST_START_TIMEOUT_SECONDS))
  local output status

  while (( SECONDS < deadline )); do
    output="$(vastai_cmd show instance "$instance_id" --raw 2>/dev/null || true)"
    status="$(printf '%s\n' "$output" | jq -r '
      if type == "array" then .[0] else . end
      | .actual_status? // .status? // .cur_state? // empty
    ' 2>/dev/null | head -n 1)"

    case "$status" in
      running)
        return 0
        ;;
      exited|unknown|offline)
        die "Vast.ai instance $instance_id entered status $status"
        ;;
    esac
    sleep 10
  done

  die "timed out waiting for Vast.ai instance $instance_id to become running"
}

wait_for_vast_ssh() {
  local instance_id="$1"
  local deadline=$((SECONDS + VAST_START_TIMEOUT_SECONDS))
  local info=""
  local instance_info=""

  while (( SECONDS < deadline )); do
    instance_info="$(vastai_cmd show instance "$instance_id" --raw 2>/dev/null || true)"
    if parse_vast_direct_ssh_info "$instance_info"; then
      return 0
    fi

    info="$(vastai_cmd ssh-url "$instance_id" 2>/dev/null || true)"
    if printf '%s\n' "$info" | grep -Eq 'ssh://|[[:alnum:]_.-]+@[[:alnum:]_.-]+'; then
      parse_vast_ssh_info "$info"
      return 0
    fi
    sleep 10
  done

  die "timed out waiting for SSH info for Vast.ai instance $instance_id"
}

wait_for_remote_ssh_ready() {
  local deadline=$((SECONDS + $(remote_start_timeout_seconds)))

  while (( SECONDS < deadline )); do
    if remote_ssh 'true' >/dev/null 2>&1; then
      return 0
    fi
    sleep 10
  done

  die "timed out waiting for SSH to become ready on $SSH_TARGET:$SSH_PORT"
}

wait_for_remote_ollama_ready() {
  local deadline=$((SECONDS + $(remote_start_timeout_seconds)))

  while (( SECONDS < deadline )); do
    if remote_ssh 'curl -fsS http://127.0.0.1:11434/api/version >/dev/null' >/dev/null 2>&1; then
      return 0
    fi
    sleep 5
  done

  die "timed out waiting for remote Ollama API"
}

open_ollama_tunnel() {
  printf 'opening tunnel: %s:%s -> remote localhost:11434\n' "$LOCAL_OLLAMA_BIND_HOST" "$LOCAL_OLLAMA_PORT"
  rm -f "$TUNNEL_SOCKET_FILE" "$TUNNEL_PID_FILE"

  local args
  args="$(ssh_base_args)"
  # shellcheck disable=SC2086
  ssh $args -M -S "$TUNNEL_SOCKET_FILE" -f -N -L "${LOCAL_OLLAMA_BIND_HOST}:${LOCAL_OLLAMA_PORT}:127.0.0.1:11434" "$SSH_TARGET"

  # shellcheck disable=SC2086
  if ssh $args -S "$TUNNEL_SOCKET_FILE" -O check "$SSH_TARGET" >/dev/null 2>&1; then
    pgrep -f "ssh .*${TUNNEL_SOCKET_FILE}" | head -n 1 > "$TUNNEL_PID_FILE" || true
    printf '%s\n' "$SSH_TARGET" > "$SSH_TARGET_FILE"
    printf '%s\n' "$SSH_PORT" > "$SSH_PORT_FILE"
    printf '%s\n' "${SSH_IDENTITY_FILE:-}" > "$SSH_IDENTITY_FILE_STATE"
    printf 'ready. Open WebUI should now see Ollama at http://localhost:%s\n' "$LOCAL_OLLAMA_PORT"
    if [[ -s "$TUNNEL_PID_FILE" ]]; then
      printf 'tunnel pid: %s\n' "$(cat "$TUNNEL_PID_FILE")"
    fi
    return 0
  fi

  die "tunnel failed to start"
}
