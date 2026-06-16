#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
parse_common_args "$@"

need_command ssh
need_command jq
need_command curl
load_config
ensure_state_dir

if [[ -f "$TUNNEL_PID_FILE" ]] && kill -0 "$(cat "$TUNNEL_PID_FILE")" 2>/dev/null; then
  BASE_URL="http://${LOCAL_OLLAMA_BIND_HOST}:${LOCAL_OLLAMA_PORT}"
  if curl -fsS "$BASE_URL/api/version" >/dev/null 2>&1; then
    printf 'tunnel already running with pid %s\n' "$(cat "$TUNNEL_PID_FILE")"
    printf 'pulling configured model %s through existing tunnel...\n' "$OLLAMA_MODEL"
    curl -fsS "$BASE_URL/api/pull" \
      -H 'Content-Type: application/json' \
      -d "$(jq -cn --arg model "$OLLAMA_MODEL" '{model: $model}')"
    printf '\nmodel ready: %s\n' "$OLLAMA_MODEL"
    printf 'Refresh Open WebUI if it does not appear immediately.\n'
    exit 0
  fi

  die "tunnel pid $(cat "$TUNNEL_PID_FILE") exists but Ollama is not reachable at $BASE_URL; run scripts/stop-ai.sh --config $CONFIG_FILE, then attach again"
fi

if [[ "$CLOUD_MODE" == "runpodctl" ]]; then
  need_runpodctl
  [[ -f "$RUNPOD_POD_ID_FILE" ]] || die "no current pod id found at $RUNPOD_POD_ID_FILE"
  POD_ID="$(cat "$RUNPOD_POD_ID_FILE")"

  printf 'waiting for SSH info for pod %s...\n' "$POD_ID"
  wait_for_runpod_ssh "$POD_ID"
  printf 'waiting for SSH service to accept commands...\n'
  wait_for_remote_ssh_ready
elif [[ "$CLOUD_MODE" == "manual-ssh" ]]; then
  [[ -n "${SSH_TARGET:-}" ]] || die "SSH_TARGET is empty in $CONFIG_FILE"
  printf 'waiting for SSH service to accept commands...\n'
  wait_for_remote_ssh_ready
elif [[ "$CLOUD_MODE" == "vastai" ]]; then
  need_vastai
  [[ -f "$VAST_INSTANCE_ID_FILE" ]] || die "no current Vast.ai instance id found at $VAST_INSTANCE_ID_FILE"
  INSTANCE_ID="$(cat "$VAST_INSTANCE_ID_FILE")"

  printf 'waiting for Vast.ai instance %s to become running...\n' "$INSTANCE_ID"
  wait_for_vast_instance_running "$INSTANCE_ID"
  printf 'waiting for Vast.ai SSH info...\n'
  wait_for_vast_ssh "$INSTANCE_ID"
  printf 'waiting for SSH service to accept commands...\n'
  wait_for_remote_ssh_ready
else
  die "unsupported CLOUD_MODE=$CLOUD_MODE"
fi

printf 'checking remote Ollama on %s...\n' "$SSH_TARGET"
if ! remote_ssh 'command -v ollama >/dev/null'; then
  printf 'installing Ollama on remote server...\n'
  remote_ssh 'apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y curl ca-certificates zstd'
  remote_ssh 'curl -fsSL https://ollama.com/install.sh | sh'
fi

remote_ssh 'curl -fsS http://127.0.0.1:11434/api/version >/dev/null 2>&1 || (OLLAMA_HOST=127.0.0.1:11434 nohup ollama serve </dev/null >/tmp/ollama.log 2>&1 &)'
printf 'waiting for remote Ollama API...\n'
wait_for_remote_ollama_ready

printf 'pulling model %s on remote server...\n' "$OLLAMA_MODEL"
remote_ssh "ollama pull $(printf '%q' "$OLLAMA_MODEL")"

open_ollama_tunnel
