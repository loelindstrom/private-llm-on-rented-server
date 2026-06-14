#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

need_command ssh
need_command jq
load_config
ensure_state_dir

if [[ -f "$TUNNEL_PID_FILE" ]] && kill -0 "$(cat "$TUNNEL_PID_FILE")" 2>/dev/null; then
  die "tunnel already running with pid $(cat "$TUNNEL_PID_FILE")"
fi

if [[ "$CLOUD_MODE" == "runpodctl" ]]; then
  need_runpodctl
  TEMPLATE_ID="${RUNPOD_TEMPLATE_ID:-}"
  if [[ -z "$TEMPLATE_ID" && -f "$RUNPOD_TEMPLATE_ID_FILE" ]]; then
    TEMPLATE_ID="$(cat "$RUNPOD_TEMPLATE_ID_FILE")"
  fi
  [[ -n "$TEMPLATE_ID" ]] || die "RUNPOD_TEMPLATE_ID is empty; run scripts/runpod-create-template.sh first or set it in config/local.env"

  printf 'creating RunPod pod from template %s...\n' "$TEMPLATE_ID"
  OUTPUT="$(
    runpodctl_cmd pod create \
      --template-id "$TEMPLATE_ID" \
      --name "$RUNPOD_POD_NAME" \
      --gpu-id "$RUNPOD_GPU_ID" \
      --gpu-count "$RUNPOD_GPU_COUNT" \
      --cloud-type "$RUNPOD_CLOUD_TYPE" \
      --ssh \
      --terminate-after 8h
  )"
  printf '%s\n' "$OUTPUT"

  POD_ID="$(printf '%s\n' "$OUTPUT" | grep -Eo '[a-zA-Z0-9]{8,}' | tail -n 1 || true)"
  [[ -n "$POD_ID" ]] || die "could not infer pod id from runpodctl output"
  printf '%s\n' "$POD_ID" > "$RUNPOD_POD_ID_FILE"

  printf 'waiting for SSH info for pod %s...\n' "$POD_ID"
  wait_for_runpod_ssh "$POD_ID"
elif [[ "$CLOUD_MODE" == "manual-ssh" ]]; then
  [[ -n "${SSH_TARGET:-}" ]] || die "SSH_TARGET is empty in config/local.env"
else
  die "unsupported CLOUD_MODE=$CLOUD_MODE"
fi

printf 'checking remote Ollama on %s...\n' "$SSH_TARGET"
if ! remote_ssh 'command -v ollama >/dev/null'; then
  die "ollama is not installed on the remote server; use an Ollama image/template"
fi
remote_ssh 'pgrep -x ollama >/dev/null || pgrep -f "ollama serve" >/dev/null || (nohup ollama serve >/tmp/ollama.log 2>&1 &)'

printf 'pulling model %s on remote server...\n' "$OLLAMA_MODEL"
remote_ssh "ollama pull $(printf '%q' "$OLLAMA_MODEL")"

printf 'opening tunnel: localhost:%s -> remote localhost:11434\n' "$LOCAL_OLLAMA_PORT"
SSH_ARGS="$(ssh_base_args)"
# shellcheck disable=SC2086
ssh $SSH_ARGS -N -L "${LOCAL_OLLAMA_PORT}:127.0.0.1:11434" "$SSH_TARGET" &
TUNNEL_PID=$!
printf '%s\n' "$TUNNEL_PID" > "$TUNNEL_PID_FILE"

sleep 1
if ! kill -0 "$TUNNEL_PID" 2>/dev/null; then
  rm -f "$TUNNEL_PID_FILE"
  die "tunnel failed to start"
fi

printf 'ready. Open WebUI should now see Ollama at http://localhost:%s\n' "$LOCAL_OLLAMA_PORT"
printf 'tunnel pid: %s\n' "$TUNNEL_PID"
