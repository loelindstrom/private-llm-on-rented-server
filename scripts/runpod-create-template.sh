#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

need_runpodctl
load_config
ensure_state_dir

printf 'creating RunPod template %s...\n' "$RUNPOD_TEMPLATE_NAME"
OUTPUT="$(
  runpodctl_cmd template create \
    --name "$RUNPOD_TEMPLATE_NAME" \
    --image "$RUNPOD_IMAGE" \
    --container-disk-in-gb "$RUNPOD_CONTAINER_DISK_GB" \
    --volume-in-gb "$RUNPOD_VOLUME_GB" \
    --volume-mount-path "$RUNPOD_VOLUME_MOUNT_PATH" \
    --ports "$RUNPOD_PORTS" \
    --env "$RUNPOD_ENV" \
    --readme "Private Ollama pod for local Open WebUI over SSH tunnel."
)"

printf '%s\n' "$OUTPUT"

TEMPLATE_ID="$(printf '%s\n' "$OUTPUT" | grep -Eo '[a-zA-Z0-9]{8,}' | tail -n 1 || true)"
if [[ -n "$TEMPLATE_ID" ]]; then
  printf '%s\n' "$TEMPLATE_ID" > "$RUNPOD_TEMPLATE_ID_FILE"
  printf '\nSaved possible template id to %s: %s\n' "$RUNPOD_TEMPLATE_ID_FILE" "$TEMPLATE_ID"
  printf 'If this is not the template id, set RUNPOD_TEMPLATE_ID manually in config/local.env.\n'
else
  printf '\nCould not infer template id from output. Set RUNPOD_TEMPLATE_ID in config/local.env.\n'
fi
