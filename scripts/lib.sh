#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$ROOT_DIR/bin:$PATH"
CONFIG_FILE="$ROOT_DIR/config/local.env"
STATE_DIR="$ROOT_DIR/state"
RUNPOD_HOME_DIR="$ROOT_DIR/.runpod-home"
TUNNEL_PID_FILE="$STATE_DIR/tunnel.pid"
RUNPOD_POD_ID_FILE="$STATE_DIR/runpod-pod-id"
RUNPOD_TEMPLATE_ID_FILE="$STATE_DIR/runpod-template-id"

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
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

load_config() {
  [[ -f "$CONFIG_FILE" ]] || die "missing $CONFIG_FILE; copy config/example.env first"
  # shellcheck disable=SC1090
  set -a
  source "$CONFIG_FILE"
  set +a

  LOCAL_OLLAMA_PORT="${LOCAL_OLLAMA_PORT:-11434}"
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
  RUNPOD_PORTS="${RUNPOD_PORTS:-22/tcp}"
  RUNPOD_ENV="${RUNPOD_ENV:-{\"OLLAMA_FLASH_ATTENTION\":\"1\",\"OLLAMA_NUM_PARALLEL\":\"1\",\"OLLAMA_MAX_LOADED_MODELS\":\"1\"}}"
  RUNPOD_START_TIMEOUT_SECONDS="${RUNPOD_START_TIMEOUT_SECONDS:-300}"
}

ssh_base_args() {
  local args=(-p "$SSH_PORT" -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3)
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
