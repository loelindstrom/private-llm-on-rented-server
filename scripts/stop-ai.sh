#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
parse_common_args "$@"

load_config
ensure_state_dir
need_command kill

if [[ -z "${SSH_TARGET:-}" && -f "$SSH_TARGET_FILE" ]]; then
  SSH_TARGET="$(cat "$SSH_TARGET_FILE")"
fi
if [[ -f "$SSH_PORT_FILE" ]]; then
  SSH_PORT="$(cat "$SSH_PORT_FILE")"
fi
if [[ -z "${SSH_IDENTITY_FILE:-}" && -f "$SSH_IDENTITY_FILE_STATE" ]]; then
  SSH_IDENTITY_FILE="$(cat "$SSH_IDENTITY_FILE_STATE")"
fi

if [[ -S "$TUNNEL_SOCKET_FILE" ]]; then
  if [[ -n "${SSH_TARGET:-}" ]]; then
    SSH_ARGS="$(ssh_base_args)"
    printf 'stopping SSH tunnel...\n'
    # shellcheck disable=SC2086
    ssh $SSH_ARGS -S "$TUNNEL_SOCKET_FILE" -O exit "$SSH_TARGET" >/dev/null 2>&1 || true
  fi
  if [[ -f "$TUNNEL_PID_FILE" ]]; then
    PID="$(cat "$TUNNEL_PID_FILE")"
    if kill -0 "$PID" 2>/dev/null; then
      printf 'stopping tunnel pid %s...\n' "$PID"
      kill "$PID" 2>/dev/null || true
    fi
  fi
  rm -f "$TUNNEL_SOCKET_FILE" "$TUNNEL_PID_FILE" "$SSH_TARGET_FILE" "$SSH_PORT_FILE" "$SSH_IDENTITY_FILE_STATE"
elif [[ -f "$TUNNEL_PID_FILE" ]]; then
  PID="$(cat "$TUNNEL_PID_FILE")"
  if kill -0 "$PID" 2>/dev/null; then
    printf 'stopping tunnel pid %s...\n' "$PID"
    kill "$PID"
  fi
  rm -f "$TUNNEL_PID_FILE" "$SSH_TARGET_FILE" "$SSH_PORT_FILE" "$SSH_IDENTITY_FILE_STATE"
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
elif [[ "$CLOUD_MODE" == "vastai" ]]; then
  need_vastai
  if [[ -f "$VAST_INSTANCE_ID_FILE" ]]; then
    INSTANCE_ID="$(cat "$VAST_INSTANCE_ID_FILE")"
    printf 'destroying Vast.ai instance %s to stop billing...\n' "$INSTANCE_ID"
    vastai_cmd destroy instance "$INSTANCE_ID" -y --raw
    rm -f "$VAST_INSTANCE_ID_FILE"
  else
    printf 'no Vast.ai instance id file found; check vastai show instances for active instances\n'
  fi
elif [[ -n "${TERMINATE_COMMAND:-}" ]]; then
  printf 'running terminate command...\n'
  bash -lc "$TERMINATE_COMMAND"
else
  printf 'TERMINATE_COMMAND is empty; terminate/stop your cloud pod manually for now.\n'
fi
