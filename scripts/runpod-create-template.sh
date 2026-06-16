#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

need_runpodctl
load_config
ensure_state_dir

printf 'creating RunPod template %s...\n' "$RUNPOD_TEMPLATE_NAME"
set +e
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
  2>&1
)"
STATUS=$?
set -e

printf '%s\n' "$OUTPUT"

if (( STATUS != 0 )); then
  if printf '%s\n' "$OUTPUT" | grep -qi 'Template name must be unique'; then
    printf '\nTemplate already exists. Looking up user templates by name...\n'
    LIST_OUTPUT="$(runpodctl_cmd template list --type user --limit 100 --output json)"
    TEMPLATE_ID="$(find_runpod_template_id_by_name "$LIST_OUTPUT" "$RUNPOD_TEMPLATE_NAME")"
    if [[ -n "$TEMPLATE_ID" ]]; then
      printf '%s\n' "$TEMPLATE_ID" > "$RUNPOD_TEMPLATE_ID_FILE"
      printf 'Saved existing template id to %s: %s\n' "$RUNPOD_TEMPLATE_ID_FILE" "$TEMPLATE_ID"
      exit 0
    fi

    printf 'Could not find the existing template id from `runpodctl template list --type user`.\n'
    printf 'Open RunPod templates, copy the id for "%s", and set RUNPOD_TEMPLATE_ID in config/local.env.\n' "$RUNPOD_TEMPLATE_NAME"
    exit 1
  fi

  exit "$STATUS"
fi

TEMPLATE_ID="$(parse_runpod_id "$OUTPUT" id templateId template_id)"
if [[ -n "$TEMPLATE_ID" ]]; then
  printf '%s\n' "$TEMPLATE_ID" > "$RUNPOD_TEMPLATE_ID_FILE"
  printf '\nSaved template id to %s: %s\n' "$RUNPOD_TEMPLATE_ID_FILE" "$TEMPLATE_ID"
else
  printf '\nCould not find a template id in the JSON output.\n'
  printf 'Set RUNPOD_TEMPLATE_ID manually in config/local.env, or paste the non-secret command output here.\n'
fi
