#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

need_runpodctl
ensure_state_dir

printf 'RunPod CLI config will be stored in %s\n' "$RUNPOD_HOME_DIR"
printf 'Use your RunPod API key when prompted. It will not be written to this chat.\n\n'
runpodctl_cmd doctor

