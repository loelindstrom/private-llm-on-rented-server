#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
parse_common_args "$@"

load_config
ensure_state_dir
need_vastai

printf 'creating Vast.ai template %s...\n' "$VAST_TEMPLATE_NAME"

CREATE_TEMPLATE_ARGS=(
  create template
  --name "$VAST_TEMPLATE_NAME"
  --image "$VAST_IMAGE"
  --env "$VAST_ENV"
  --search_params "$VAST_SEARCH_QUERY"
  --disk_space "$VAST_DISK_GB"
  --desc "Private Ollama over SSH tunnel"
  --readme "Private Ollama instance for local Open WebUI. Ollama is accessed over SSH tunnel; port 11434 is not exposed publicly."
  --ssh
  --direct
  --raw
)
if [[ -n "$VAST_ONSTART_CMD" ]]; then
  CREATE_TEMPLATE_ARGS+=(--onstart-cmd "$VAST_ONSTART_CMD")
fi

OUTPUT="$(vastai_cmd "${CREATE_TEMPLATE_ARGS[@]}")"
printf '%s\n' "$OUTPUT"

TEMPLATE_HASH="$(parse_vast_template_hash "$OUTPUT")"
if [[ -n "$TEMPLATE_HASH" ]]; then
  printf '%s\n' "$TEMPLATE_HASH" > "$VAST_TEMPLATE_HASH_FILE"
  printf 'saved Vast.ai template hash to %s\n' "$VAST_TEMPLATE_HASH_FILE"
else
  printf 'Could not parse template hash. If you want to use this template, copy its hash into VAST_TEMPLATE_HASH.\n'
fi
