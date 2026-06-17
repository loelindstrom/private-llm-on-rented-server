#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

if [[ $# -eq 0 && ! -f "$CONFIG_FILE" && -f "$ROOT_DIR/config/runpod-light.env" ]]; then
  CONFIG_FILE="$ROOT_DIR/config/runpod-light.env"
fi

parse_common_args "$@"

check_command() {
  local command_name="$1"
  if command -v "$command_name" >/dev/null 2>&1; then
    printf 'ok: %s\n' "$command_name"
  else
    printf 'missing: %s\n' "$command_name"
    return 1
  fi
}

load_config
ensure_state_dir

missing=0
check_command ssh || missing=1
check_command curl || missing=1
check_command jq || missing=1
check_command docker || missing=1

if command -v docker >/dev/null 2>&1; then
  if docker compose version >/dev/null 2>&1; then
    printf 'ok: docker compose\n'
  else
    printf 'missing: docker compose plugin\n'
    missing=1
  fi
fi

case "$CLOUD_MODE" in
  runpodctl)
    if [[ -x "$ROOT_DIR/bin/runpodctl" ]] || command -v runpodctl >/dev/null 2>&1; then
      printf 'ok: runpodctl\n'
    else
      printf 'missing: runpodctl\n'
      missing=1
    fi
    printf 'auth check: run scripts/runpod-doctor.sh when setting up RunPod.\n'
    ;;
  vastai)
    if [[ -x "$ROOT_DIR/bin/vastai" ]] || command -v vastai >/dev/null 2>&1; then
      printf 'ok: vastai\n'
    else
      printf 'missing: vastai CLI. Install with: python3 -m pip install vastai\n'
      missing=1
    fi
    if [[ -f "$VAST_CONFIG_DIR/vastai/vast_api_key" || -n "${VAST_API_KEY:-}" ]]; then
      printf 'ok: Vast.ai API key configured\n'
    else
      printf 'missing: Vast.ai API key. Run scripts/vast-doctor.sh.\n'
      missing=1
    fi
    ;;
  *)
    printf 'warning: unsupported CLOUD_MODE=%s in %s\n' "$CLOUD_MODE" "$CONFIG_FILE"
    ;;
esac

if (( missing )); then
  exit 1
fi

printf '\nReady for profile: %s\n' "$CONFIG_FILE"
