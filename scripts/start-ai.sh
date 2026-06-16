#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
parse_common_args "$@"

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

  if [[ -n "$TEMPLATE_ID" ]]; then
    printf 'creating RunPod pod from template %s...\n' "$TEMPLATE_ID"
  else
    printf 'creating RunPod pod from image %s...\n' "$RUNPOD_IMAGE"
  fi
  TERMINATE_AT=""
  if [[ "${RUNPOD_AUTO_TERMINATE_HOURS:-0}" != "0" ]]; then
    TERMINATE_AT="$(future_utc_timestamp "$RUNPOD_AUTO_TERMINATE_HOURS" || true)"
    [[ -n "$TERMINATE_AT" ]] || die "could not compute auto-terminate timestamp"
  fi
  POD_CREATE_ARGS=(
    pod create
    --name "$RUNPOD_POD_NAME"
    --gpu-id "$RUNPOD_GPU_ID"
    --gpu-count "$RUNPOD_GPU_COUNT"
    --cloud-type "$RUNPOD_CLOUD_TYPE"
    --container-disk-in-gb "$RUNPOD_CONTAINER_DISK_GB"
    --volume-in-gb "$RUNPOD_VOLUME_GB"
    --volume-mount-path "$RUNPOD_VOLUME_MOUNT_PATH"
    --ssh
  )
  if [[ -n "$TEMPLATE_ID" ]]; then
    POD_CREATE_ARGS+=(--template-id "$TEMPLATE_ID")
  else
    POD_CREATE_ARGS+=(--image "$RUNPOD_IMAGE" --ports "$RUNPOD_PORTS" --env "$RUNPOD_ENV")
  fi
  if [[ -n "$RUNPOD_MIN_CUDA_VERSION" ]]; then
    POD_CREATE_ARGS+=(--min-cuda-version "$RUNPOD_MIN_CUDA_VERSION")
  fi
  if [[ -n "$TERMINATE_AT" ]]; then
    POD_CREATE_ARGS+=(--terminate-after "$TERMINATE_AT")
  fi
  OUTPUT="$(
    runpodctl_cmd "${POD_CREATE_ARGS[@]}"
  )"
  printf '%s\n' "$OUTPUT"

  POD_ID="$(parse_runpod_id "$OUTPUT" id podId pod_id)"
  [[ -n "$POD_ID" ]] || die "could not find pod id in runpodctl JSON output"
  printf '%s\n' "$POD_ID" > "$RUNPOD_POD_ID_FILE"

  printf 'waiting for SSH info for pod %s...\n' "$POD_ID"
  wait_for_runpod_ssh "$POD_ID"
  printf 'waiting for SSH service to accept commands...\n'
  wait_for_remote_ssh_ready
elif [[ "$CLOUD_MODE" == "manual-ssh" ]]; then
  [[ -n "${SSH_TARGET:-}" ]] || die "SSH_TARGET is empty in $CONFIG_FILE"
  wait_for_remote_ssh_ready
elif [[ "$CLOUD_MODE" == "vastai" ]]; then
  need_vastai

  OFFER_ID="$(select_vast_offer_id)"
  printf 'creating Vast.ai instance from offer %s...\n' "$OFFER_ID"

  TEMPLATE_HASH="$VAST_TEMPLATE_HASH"
  if [[ -z "$TEMPLATE_HASH" && -f "$VAST_TEMPLATE_HASH_FILE" ]]; then
    TEMPLATE_HASH="$(cat "$VAST_TEMPLATE_HASH_FILE")"
  fi

  VAST_CREATE_ARGS=(
    create instance "$OFFER_ID"
    --disk "$VAST_DISK_GB"
    --ssh
    --direct
    --label "$VAST_LABEL"
    --cancel-unavail
    --raw
  )
  if [[ "$VAST_USE_TEMPLATE" == "1" ]]; then
    [[ -n "$TEMPLATE_HASH" ]] || die "VAST_USE_TEMPLATE=1 but no VAST_TEMPLATE_HASH is set; run scripts/vast-create-template.sh first"
    VAST_CREATE_ARGS+=(--template_hash "$TEMPLATE_HASH")
  else
    VAST_CREATE_ARGS+=(--image "$VAST_IMAGE" --env "$VAST_ENV")
  fi
  if [[ -n "$VAST_ONSTART_CMD" ]]; then
    VAST_CREATE_ARGS+=(--onstart-cmd "$VAST_ONSTART_CMD")
  fi

  OUTPUT="$(vastai_cmd "${VAST_CREATE_ARGS[@]}")"
  printf '%s\n' "$OUTPUT"

  INSTANCE_ID="$(parse_vast_id "$OUTPUT")"
  [[ -n "$INSTANCE_ID" ]] || die "could not find Vast.ai instance id in create output"
  printf '%s\n' "$INSTANCE_ID" > "$VAST_INSTANCE_ID_FILE"

  vast_attach_ssh_key "$INSTANCE_ID"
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
