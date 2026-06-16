#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
parse_common_args "$@"

load_config
ensure_state_dir

if ! command -v vastai >/dev/null 2>&1 && [[ ! -x "$ROOT_DIR/bin/vastai" ]]; then
  die "missing vastai CLI. Install it with: pip install vastai"
fi

KEY_FILE="$VAST_CONFIG_DIR/vastai/vast_api_key"
if [[ -z "${VAST_API_KEY:-}" && ! -f "$KEY_FILE" ]]; then
  printf 'Paste your Vast.ai API key. It will be stored in %s\n' "$KEY_FILE"
  read -r -s -p "Vast.ai API key: " VAST_API_KEY_INPUT
  printf '\n'
  [[ -n "$VAST_API_KEY_INPUT" ]] || die "empty API key"
  mkdir -p "$(dirname "$KEY_FILE")"
  umask 077
  printf '%s\n' "$VAST_API_KEY_INPUT" > "$KEY_FILE"
fi

printf 'checking Vast.ai account...\n'
vastai_cmd show user --raw

printf '\nVast.ai CLI is ready for this workspace.\n'
