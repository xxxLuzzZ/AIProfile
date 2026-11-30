#!/usr/bin/env bash
# Configure per-machine proxy port and immediately refresh Antigravity proxy launchers (macOS / Linux)
# Usage:
#   ./scripts/set-proxy-port.sh 7890
#   ./scripts/set-proxy-port.sh --port 7890 [--host 127.0.0.1] [--dry-run]

set -euo pipefail

PORT=""
HOST_ADDR="127.0.0.1"
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --port) PORT="$2"; shift 2 ;;
    --host) HOST_ADDR="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help)
      echo "Usage: $0 [PORT] [--port PORT] [--host 127.0.0.1] [--dry-run]"
      exit 0 ;;
    *)
      if [[ -z "$PORT" && "$1" =~ ^[0-9]+$ ]]; then
        PORT="$1"; shift
      else
        echo "Unknown argument: $1" >&2; exit 1
      fi ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
LOCAL_CFG="$PROFILE_ROOT/proxy.local.json"

CUR_PORT="7897"
if [[ -f "$LOCAL_CFG" ]]; then
  parsed="$(grep -oE '"port"[[:space:]]*:[[:space:]]*[0-9]+' "$LOCAL_CFG" | grep -oE '[0-9]+' | head -n 1 || true)"
  [[ -n "$parsed" ]] && CUR_PORT="$parsed"
fi

if [[ -z "$PORT" ]]; then
  echo "当前本机代理配置: http://${HOST_ADDR}:${CUR_PORT}"
  read -r -p "请输入新的代理端口号 (1-65535，直接回车保持 ${CUR_PORT}): " input_port
  PORT="${input_port:-$CUR_PORT}"
fi

if ! [[ "$PORT" =~ ^[0-9]+$ ]] || (( PORT < 1 || PORT > 65535 )); then
  echo "ERROR: 无效端口号: $PORT (必须为 1-65535)" >&2
  exit 1
fi

PROXY_URL="http://${HOST_ADDR}:${PORT}"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "[DRY-RUN] Save $LOCAL_CFG -> $PROXY_URL"
  "$SCRIPT_DIR/sync-profile.sh" --only-proxy-launcher --proxy-url "$PROXY_URL" --dry-run
else
  cat > "$LOCAL_CFG" <<EOF
{
  "host": "$HOST_ADDR",
  "port": $PORT,
  "url": "$PROXY_URL"
}
EOF
  echo "[SAVED]   $LOCAL_CFG -> $PROXY_URL (已被 .gitignore 忽略，仅对本机生效)"
  "$SCRIPT_DIR/sync-profile.sh" --only-proxy-launcher --proxy-url "$PROXY_URL"
fi