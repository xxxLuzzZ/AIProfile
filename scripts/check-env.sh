#!/usr/bin/env bash
# macOS / Linux AI Environment Preflight & Health Check
# Usage: ./scripts/check-env.sh [--proxy-url http://127.0.0.1:7897] [--check-network]

set -uo pipefail

PROXY_URL=""
CHECK_NETWORK=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --proxy-url) PROXY_URL="$2"; shift 2 ;;
    --check-network) CHECK_NETWORK=1; shift ;;
    -h|--help)
      echo "Usage: $0 [--proxy-url http://127.0.0.1:7897] [--check-network]"
      exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
if [[ -z "$PROXY_URL" && -f "$PROFILE_ROOT/proxy.local.json" ]]; then
  PROXY_URL="$(grep -oE '"url"[[:space:]]*:[[:space:]]*"[^"]+"' "$PROFILE_ROOT/proxy.local.json" | sed -E 's/.*"url"[[:space:]]*:[[:space:]]*"([^"]+)"/\1/' | head -n 1 || true)"
fi
PROXY_URL="${PROXY_URL:-http://127.0.0.1:7897}"
OS_NAME="$(uname -s)"
ARCH_NAME="$(uname -m)"

MISSING_COUNT=0
WARN_COUNT=0
MISSING_RT=0

row() {
  local status="$1" name="$2" detail="$3"
  printf "  [%-4s] %-22s %s\n" "$status" "$name" "$detail"
}

check_cli() {
  local cmd="$1" ver_flag="$2" label="$3" required="$4" hint="$5"
  local path
  path="$(command -v "$cmd" 2>/dev/null || true)"
  if [[ -z "$path" ]]; then
    if [[ "$required" == "1" ]]; then
      row "MISS" "$label" "未安装 -> 建议: $hint"
      MISSING_COUNT=$((MISSING_COUNT + 1))
    else
      row "OPT" "$label" "未安装（可选）-> $hint"
    fi
    return
  fi
  local ver
  ver="$("$path" "$ver_flag" 2>&1 | head -n 1 || true)"
  row "OK" "$label" "$ver ($path)"
}

echo "=== AI Environment Health Check ($OS_NAME / $ARCH_NAME) ==="
echo "Profile Root : $PROFILE_ROOT"
echo "Proxy URL    : $PROXY_URL"
echo ""

echo "[1/5] 基础运行环境与命令行工具"
check_cli git     "--version" "Git"             1 "brew install git / apt install git"
check_cli node    "-v"        "Node.js"         1 "brew install node / nvm install --lts"
check_cli npm     "-v"        "npm / npx"       1 "随 Node.js 一起安装"
check_cli python3 "--version" "Python 3"        1 "brew install python / apt install python3"
check_cli curl    "--version" "curl"            1 "系统包管理器安装 curl"
check_cli tar     "--version" "tar"             1 "系统包管理器安装 tar"
check_cli unzip   "-v"        "unzip"           1 "brew install unzip / apt install unzip"
check_cli uv      "--version" "uv (Python/MCP)" 0 "curl -LsSf https://astral.sh/uv/install.sh | sh"
check_cli aria2c  "--version" "aria2c (多线程)" 0 "brew install aria2 / apt install aria2"
check_cli rg      "--version" "ripgrep (rg)"    0 "brew install ripgrep / apt install ripgrep"

GIT_NAME="$(git config --global user.name 2>/dev/null || true)"
GIT_EMAIL="$(git config --global user.email 2>/dev/null || true)"
if [[ -n "$GIT_NAME" && -n "$GIT_EMAIL" ]]; then
  row "OK" "Git Identity" "已配置 user.name & user.email"
else
  row "WARN" "Git Identity" "未配置全局 user.name / user.email"
  WARN_COUNT=$((WARN_COUNT + 1))
fi

echo ""
echo "[2/5] 本地代理与网络连通性"
PROXY_HOSTPORT="${PROXY_URL#http://}"
PROXY_HOSTPORT="${PROXY_HOSTPORT#https://}"
PROXY_HOSTPORT="${PROXY_HOSTPORT%%/*}"
PROXY_HOST="${PROXY_HOSTPORT%%:*}"
PROXY_PORT="${PROXY_HOSTPORT##*:}"
if (exec 3<>"/dev/tcp/${PROXY_HOST}/${PROXY_PORT}") 2>/dev/null; then
  exec 3>&-
  row "OK" "Local Proxy Port" "${PROXY_HOST}:${PROXY_PORT} 端口已监听"
  if [[ "$CHECK_NETWORK" -eq 1 ]]; then
    for pair in \
      "GitHub API|https://api.github.com" \
      "Claude CDN|https://downloads.claude.ai/claude-code-releases/latest" \
      "Google DL|https://dl.google.com"; do
      lbl="${pair%%|*}"
      url="${pair#*|}"
      code="$(curl -s -o /dev/null -w "%{http_code}" --proxy "$PROXY_URL" --connect-timeout 5 --max-time 8 "$url" || echo 000)"
      if [[ "$code" =~ ^[234][0-9][0-9]$ ]]; then
        row "OK" "$lbl" "HTTP $code (via proxy)"
      else
        row "WARN" "$lbl" "访问失败 (code=$code)"
        WARN_COUNT=$((WARN_COUNT + 1))
      fi
    done
  fi
else
  row "WARN" "Local Proxy Port" "${PROXY_HOST}:${PROXY_PORT} 未监听（请先启动 Clash Verge Rev）"
  WARN_COUNT=$((WARN_COUNT + 1))
fi

echo ""
echo "[3/5] AI 客户端安装状态"
if [[ "$OS_NAME" == "Darwin" ]]; then
  ORCA_DIR="$HOME/Library/Application Support/orca"
  CLASH_DIR="$HOME/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev"
else
  ORCA_DIR="$HOME/.config/orca"
  CLASH_DIR="$HOME/.config/io.github.clash-verge-rev.clash-verge-rev"
fi

[[ -d "$CLASH_DIR" ]] && row "OK" "Clash Verge Rev" "$CLASH_DIR" || row "MISS" "Clash Verge Rev" "未检测到"
[[ -d "$ORCA_DIR" || -d "/Applications/Orca.app" ]] && row "OK" "Orca" "$ORCA_DIR" || row "MISS" "Orca" "未检测到"
[[ -d "$HOME/.gemini" || -d "/Applications/Antigravity.app" ]] && row "OK" "Antigravity" "$HOME/.gemini" || row "MISS" "Antigravity" "未检测到"
[[ -d "$HOME/.config/magpie" || -d "/Applications/Magpie.app" ]] && row "OK" "Magpie" "$HOME/.config/magpie" || row "MISS" "Magpie" "未检测到"
command -v claude >/dev/null 2>&1 && row "OK" "Claude Code CLI" "$(command -v claude)" || row "OPT" "Claude Code CLI" "未全局安装（可选）"
command -v codex >/dev/null 2>&1 && row "OK" "Codex CLI" "$(command -v codex)" || row "OPT" "Codex CLI" "未全局安装（可选）"

echo ""
echo "[4/5] Orca 托管运行时 (agent-runtimes)"
RT_ROOT="$ORCA_DIR/agent-runtimes"
for ag in claude codex antigravity; do
  ag_dir="$RT_ROOT/$ag"
  if [[ ! -d "$ag_dir" ]]; then
    row "MISS" "orca/$ag" "未安装 -> 询问用户后可用 scripts/install-orca-runtimes.sh --agent $ag 安装"
    MISSING_RT=$((MISSING_RT + 1))
    continue
  fi
  found_vers=""
  for vdir in "$ag_dir"/*; do
    [[ -d "$vdir" && -f "$vdir/.install-complete.json" ]] || continue
    vname="$(basename "$vdir")"
    found_vers="${found_vers:+$found_vers, }$vname"
  done
  if [[ -n "$found_vers" ]]; then
    row "OK" "orca/$ag" "已就绪 (版本: $found_vers)"
  else
    row "WARN" "orca/$ag" "目录存在但缺少 .install-complete.json"
    MISSING_RT=$((MISSING_RT + 1))
    WARN_COUNT=$((WARN_COUNT + 1))
  fi
done

echo ""
echo "[5/5] 档案挂载与记忆库状态"
check_link() {
  local label="$1" p="$2" expected="$3"
  if [[ -L "$p" ]]; then
    local tgt
    tgt="$(readlink "$p")"
    if [[ "$tgt" == "$expected" ]]; then
      row "OK" "$label" "-> $tgt"
    else
      row "WARN" "$label" "当前指向 $tgt（非 $expected）"
    fi
  else
    row "OPT" "$label" "未挂载（运行 scripts/sync-profile.sh 挂载）"
  fi
}
check_link "Antigravity skills" "$HOME/.gemini/config/skills" "$PROFILE_ROOT/skills"
check_link "Antigravity rules"  "$HOME/.gemini/config/rules"  "$PROFILE_ROOT/rules"
check_link "Orca skills"        "$ORCA_DIR/antigravity-chat/config/skills" "$PROFILE_ROOT/skills"
check_link "Orca rules"         "$ORCA_DIR/antigravity-chat/config/rules"  "$PROFILE_ROOT/rules"
check_link "Claude skills"      "$HOME/.claude/skills" "$PROFILE_ROOT/skills"

# Codex per-skill symlinks & AGENTS.md
codex_total=0
codex_ok=0
codex_bad=()
for d in "$PROFILE_ROOT/skills"/*; do
  [[ -d "$d" ]] || continue
  sname="$(basename "$d")"
  [[ "$sname" == .* ]] && continue
  [[ "$sname" == remotion-* ]] && continue
  [[ -f "$d/SKILL.md" ]] || continue
  codex_total=$((codex_total + 1))
  lp="$HOME/.codex/skills/$sname"
  if [[ -L "$lp" && "$(readlink "$lp")" == "$d" ]]; then
    codex_ok=$((codex_ok + 1))
  else
    codex_bad+=("$sname")
  fi
done
if [[ "$codex_total" -gt 0 && "$codex_ok" -eq "$codex_total" ]]; then
  row "OK" "Codex skills" "$codex_ok/$codex_total 已按子目录挂载 -> $PROFILE_ROOT/skills (保留 .system)"
elif [[ "$codex_ok" -gt 0 ]]; then
  row "WARN" "Codex skills" "仅 $codex_ok/$codex_total 已挂载（未挂载: ${codex_bad[*]} -> 运行 sync-profile.sh）"
  WARN_COUNT=$((WARN_COUNT + 1))
else
  row "OPT" "Codex skills" "未挂载（运行 scripts/sync-profile.sh 按子目录挂载）"
fi

if [[ -L "$HOME/.codex/AGENTS.md" && "$(readlink "$HOME/.codex/AGENTS.md")" == "$PROFILE_ROOT/rules/AGENTS.md" ]]; then
  row "OK" "Codex AGENTS.md" "-> $PROFILE_ROOT/rules/AGENTS.md"
elif [[ -f "$HOME/.codex/AGENTS.md" ]] && cmp -s "$HOME/.codex/AGENTS.md" "$PROFILE_ROOT/rules/AGENTS.md" 2>/dev/null; then
  row "OK" "Codex AGENTS.md" "已同步 ($HOME/.codex/AGENTS.md)"
elif [[ -e "$HOME/.codex/AGENTS.md" ]]; then
  row "WARN" "Codex AGENTS.md" "与档案 rules/AGENTS.md 内容不一致（运行 sync-profile.sh 同步）"
  WARN_COUNT=$((WARN_COUNT + 1))
else
  row "OPT" "Codex AGENTS.md" "未同步（运行 scripts/sync-profile.sh 同步）"
fi

if [[ -x "$HOME/.memsearch-env/bin/memsearch" ]]; then
  row "OK" "memsearch venv" "已安装 ($HOME/.memsearch-env/bin/memsearch)"
else
  row "OPT" "memsearch venv" "未安装（可选）"
fi

echo ""
if [[ "$MISSING_COUNT" -eq 0 && "$WARN_COUNT" -eq 0 && "$MISSING_RT" -eq 0 ]]; then
  echo "[PASS] 所有核心 AI 环境与 Orca 运行时检查项通过！"
else
  echo "[SUMMARY] 缺少核心依赖: $MISSING_COUNT | 待确认安装的 Orca 运行时: $MISSING_RT | 需留意项: $WARN_COUNT"
fi