#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
parse_common_args "$@"

need_command curl
need_command jq
load_config
ensure_state_dir

MODEL="${REMAINING_ARGS[0]:-$OLLAMA_MODEL}"
[[ -n "$MODEL" ]] || die "usage: scripts/switch-model.sh <ollama-model>"

update_config_model() {
  local model="$1"
  if grep -q '^OLLAMA_MODEL=' "$CONFIG_FILE"; then
    sed -i.bak -E "s|^OLLAMA_MODEL=.*|OLLAMA_MODEL=${model}|" "$CONFIG_FILE"
  else
    printf '\nOLLAMA_MODEL=%s\n' "$model" >> "$CONFIG_FILE"
  fi
  rm -f "$CONFIG_FILE.bak"
}

pull_via_tunnel() {
  local model="$1"
  local base_url="http://${LOCAL_OLLAMA_BIND_HOST}:${LOCAL_OLLAMA_PORT}"

  curl -fsS "$base_url/api/version" >/dev/null 2>&1 || return 1
  printf 'pulling %s through existing tunnel on %s...\n' "$model" "$base_url"
  curl -fsS "$base_url/api/pull" \
    -H 'Content-Type: application/json' \
    -d "$(jq -cn --arg model "$model" '{model: $model}')"
}

pull_via_current_pod() {
  local model="$1"

  [[ -f "$RUNPOD_POD_ID_FILE" ]] || return 1
  [[ "$CLOUD_MODE" == "runpodctl" ]] || return 1
  need_runpodctl
  POD_ID="$(cat "$RUNPOD_POD_ID_FILE")"
  wait_for_runpod_ssh "$POD_ID"
  wait_for_remote_ssh_ready
  wait_for_remote_ollama_ready
  printf 'pulling %s on current RunPod pod...\n' "$model"
  remote_ssh "ollama pull $(printf '%q' "$model")"
}

pull_via_config_ssh() {
  local model="$1"

  [[ "$CLOUD_MODE" == "manual-ssh" ]] || return 1
  [[ -n "${SSH_TARGET:-}" ]] || return 1
  wait_for_remote_ssh_ready
  wait_for_remote_ollama_ready
  printf 'pulling %s on %s...\n' "$model" "$SSH_TARGET"
  remote_ssh "ollama pull $(printf '%q' "$model")"
}

pull_via_current_vast() {
  local model="$1"

  [[ "$CLOUD_MODE" == "vastai" ]] || return 1
  [[ -f "$VAST_INSTANCE_ID_FILE" ]] || return 1
  need_vastai
  INSTANCE_ID="$(cat "$VAST_INSTANCE_ID_FILE")"
  wait_for_vast_instance_running "$INSTANCE_ID"
  wait_for_vast_ssh "$INSTANCE_ID"
  wait_for_remote_ssh_ready
  wait_for_remote_ollama_ready
  printf 'pulling %s on current Vast.ai instance...\n' "$model"
  remote_ssh "ollama pull $(printf '%q' "$model")"
}

update_config_model "$MODEL"

if pull_via_tunnel "$MODEL"; then
  printf '\nmodel ready: %s\n' "$MODEL"
  printf 'Refresh Open WebUI if it does not appear immediately.\n'
  exit 0
fi

if pull_via_current_pod "$MODEL"; then
  printf '\nmodel ready: %s\n' "$MODEL"
  printf 'Run scripts/attach-ai.sh if Open WebUI is not connected.\n'
  exit 0
fi

if pull_via_config_ssh "$MODEL"; then
  printf '\nmodel ready: %s\n' "$MODEL"
  printf 'Run scripts/attach-ai.sh --config %s if Open WebUI is not connected.\n' "$CONFIG_FILE"
  exit 0
fi

if pull_via_current_vast "$MODEL"; then
  printf '\nmodel ready: %s\n' "$MODEL"
  printf 'Run scripts/attach-ai.sh --config %s if Open WebUI is not connected.\n' "$CONFIG_FILE"
  exit 0
fi

die "no running tunnel or current pod found; start one with scripts/start-ai.sh first"
