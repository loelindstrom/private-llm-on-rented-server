#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
parse_common_args "$@"

load_config
ensure_state_dir
need_vastai

printf 'query: %s\n' "$VAST_SEARCH_QUERY"
printf 'order: %s\n' "$VAST_SEARCH_ORDER"
printf 'storage pricing: %s GB\n\n' "$VAST_DISK_GB"

vastai_cmd search offers "$VAST_SEARCH_QUERY" \
  --storage "$VAST_DISK_GB" \
  --limit "$VAST_SEARCH_LIMIT" \
  -o "$VAST_SEARCH_ORDER"
