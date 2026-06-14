#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

load_config
ensure_state_dir
need_command kill

if [[ -f "$TUNNEL_PID_FILE" ]]; then
  PID="$(cat "$TUNNEL_PID_FILE")"
  if kill -0 "$PID" 2>/dev/null; then
    printf 'stopping tunnel pid %s...\n' "$PID"
    kill "$PID"
  fi
  rm -f "$TUNNEL_PID_FILE"
else
  printf 'no tunnel pid file found; nothing local to stop\n'
fi

if [[ "$CLOUD_MODE" == "runpodctl" ]]; then
  need_runpodctl
  if [[ -f "$RUNPOD_POD_ID_FILE" ]]; then
    POD_ID="$(cat "$RUNPOD_POD_ID_FILE")"
    printf 'deleting RunPod pod %s to stop billing...\n' "$POD_ID"
    runpodctl_cmd pod delete "$POD_ID"
    rm -f "$RUNPOD_POD_ID_FILE"
  else
    printf 'no RunPod pod id file found; check runpodctl pod list for active pods\n'
  fi
elif [[ -n "${TERMINATE_COMMAND:-}" ]]; then
  printf 'running terminate command...\n'
  bash -lc "$TERMINATE_COMMAND"
else
  printf 'TERMINATE_COMMAND is empty; terminate/stop your cloud pod manually for now.\n'
fi
