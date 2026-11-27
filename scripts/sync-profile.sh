#!/usr/bin/env bash
# macOS / Linux AI Profile Sync & Unified Skill Mapper (Idempotent)
# Usage:
#   ./scripts/sync-profile.sh [--dry-run] [--include-claude] [--skip-configs] [--proxy-url http://127.0.0.1:7897]

set -euo pipefail

DRY_RUN=0
INCLUDE_CLAUDE=0
SKIP_CONFIGS=0
PROXY_URL="http://127.0.0.1:7897"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --include-claude) INCLUDE_CLAUDE=1; shift ;;
    --skip-configs) SKIP_CONFIGS=1; shift ;;
    --proxy-url) PROXY_URL="$2"; shift 2 ;;
    -h|--help)
      echo "Usage: $0 [--dry-run] [--include-claude] [--skip-configs] [--proxy-url URL]"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SKILLS_SRC="$PROFILE_ROOT/skills"
RULES_SRC="$PROFILE_ROOT/rules"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
OS_NAME="$(uname -s)"

echo "=== AI Profile Sync ($OS_NAME) ==="
echo "Profile Root : $PROFILE_ROOT"
echo "Proxy URL    : $PROXY_URL"
[[ "$DRY_RUN" -eq 1 ]] && echo "Mode         : DRY-RUN (no files will be modified)"
echo ""

backup_if_exists() {
  local p="$1"
  if [[ -e "$p" || -L "$p" ]]; then
    local bak="${p}.bak-${TIMESTAMP}"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "  [DRY-RUN] Backup: $p -> $bak"
    else
      mv "$p" "$bak"
      echo "  [BACKUP]  $p -> $bak"
    fi
  fi
}

ensure_symlink() {
  local link_path="$1"
  local target_path="$2"

  if [[ ! -e "$target_path" ]]; then
    echo "  [WARN]    Source missing: $target_path"
    return
  fi

  local parent_dir
  parent_dir="$(dirname "$link_path")"
  if [[ ! -d "$parent_dir" ]]; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "  [DRY-RUN] mkdir -p $parent_dir"
    else
      mkdir -p "$parent_dir"
    fi
  fi

  if [[ -L "$link_path" ]]; then
    local cur
    cur="$(readlink "$link_path")"
    if [[ "$cur" == "$target_path" ]]; then
      echo "  [OK]      Already linked: $link_path -> $target_path"
      return
    fi
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "  [DRY-RUN] Re-link: $link_path (was -> $cur) -> $target_path"
      return
    fi
    rm "$link_path"
  elif [[ -e "$link_path" ]]; then
    backup_if_exists "$link_path"
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "  [DRY-RUN] ln -s $target_path $link_path"
  else
    ln -s "$target_path" "$link_path"
    echo "  [LINKED]  $link_path -> $target_path"
  fi
}

copy_with_backup() {
  local src="$1"
  local dst="$2"
  [[ -f "$src" ]] || { echo "  [WARN]    Source missing: $src"; return; }
  local parent_dir
  parent_dir="$(dirname "$dst")"
  [[ "$DRY_RUN" -eq 0 ]] && mkdir -p "$parent_dir"

  if [[ -f "$dst" ]] && cmp -s "$src" "$dst"; then
    echo "  [OK]      Up to date: $dst"
    return
  fi
  [[ -e "$dst" ]] && backup_if_exists "$dst"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "  [DRY-RUN] Copy: $src -> $dst"
  else
    cp "$src" "$dst"
    echo "  [COPIED]  $dst"
  fi
}

merge_json() {
  local overlay="$1"
  local dst="$2"
  [[ -f "$overlay" ]] || return
  if [[ ! -f "$dst" ]]; then
    copy_with_backup "$overlay" "$dst"
    return
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    echo "  [WARN]    python3 not found; skipping JSON merge for $dst"
    return
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "  [DRY-RUN] Deep-merge JSON: $overlay -> $dst"
    return
  fi
  backup_if_exists "$dst"
  python3 - "$overlay" "${dst}.bak-${TIMESTAMP}" "$dst" <<'PYEOF'
import json, sys
overlay_path, old_path, dst_path = sys.argv[1], sys.argv[2], sys.argv[3]
def deep_merge(base, over):
    for k, v in over.items():
        if isinstance(base.get(k), dict) and isinstance(v, dict):
            deep_merge(base[k], v)
        else:
            base[k] = v
    return base
with open(old_path, "r", encoding="utf-8") as f:
    base = json.load(f)
with open(overlay_path, "r", encoding="utf-8") as f:
    over = json.load(f)
merged = deep_merge(base, over)
with open(dst_path, "w", encoding="utf-8") as f:
    json.dump(merged, f, indent=2, ensure_ascii=False)
    f.write("\n")
PYEOF
  echo "  [MERGED]  $dst"
}

find_antigravity_bin() {
  if [[ "$OS_NAME" == "Darwin" ]]; then
    for p in "/Applications/Antigravity.app/Contents/MacOS/Antigravity" "$HOME/Applications/Antigravity.app/Contents/MacOS/Antigravity"; do
      [[ -x "$p" ]] && { echo "$p"; return; }
    done
  fi
  command -v antigravity 2>/dev/null || true
}

find_magpie_bin() {
  if [[ "$OS_NAME" == "Darwin" ]]; then
    for p in "/Applications/Magpie.app/Contents/MacOS/magpie" "$HOME/Applications/Magpie.app/Contents/MacOS/magpie"; do
      [[ -x "$p" ]] && { echo "$p"; return; }
    done
  fi
  command -v magpie 2>/dev/null || true
}

# Resolve OS-specific app dirs
if [[ "$OS_NAME" == "Darwin" ]]; then
  ORCA_DIR="$HOME/Library/Application Support/orca"
  CLASH_DIR="$HOME/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev"
else
  ORCA_DIR="$HOME/.config/orca"
  CLASH_DIR="$HOME/.config/io.github.clash-verge-rev.clash-verge-rev"
fi

# 1. Antigravity
echo "[1/5] Antigravity"
AGY_BIN="$(find_antigravity_bin)"
GEMINI_CFG="$HOME/.gemini/config"
if [[ -n "$AGY_BIN" || -d "$HOME/.gemini" ]]; then
  ensure_symlink "$GEMINI_CFG/rules" "$RULES_SRC"
  ensure_symlink "$GEMINI_CFG/skills" "$SKILLS_SRC"

  if [[ "$SKIP_CONFIGS" -eq 0 ]]; then
    merge_json "$PROFILE_ROOT/configs/antigravity/config.portable.json" "$GEMINI_CFG/config.json"

    MAGPIE_BIN="$(find_magpie_bin)"
    MCP_TPL="$PROFILE_ROOT/configs/antigravity/mcp_config.template.json"
    if [[ -n "$MAGPIE_BIN" && -f "$MCP_TPL" ]]; then
      TMP_MCP="$(mktemp)"
      sed "s|{{MAGPIE_BIN}}|${MAGPIE_BIN}|g" "$MCP_TPL" > "$TMP_MCP"
      merge_json "$TMP_MCP" "$GEMINI_CFG/mcp_config.json"
      rm -f "$TMP_MCP"
    else
      echo "  [SKIP]    Magpie binary not found; skipped MCP magpie-artifacts wiring"
    fi
  fi

  # Dedicated Proxy Launcher
  if [[ -n "$AGY_BIN" ]]; then
    BIN_LAUNCHER="$HOME/.local/bin/antigravity-proxy"
    LAUNCHER_CONTENT="#!/usr/bin/env bash
export HTTP_PROXY=\"$PROXY_URL\"
export HTTPS_PROXY=\"$PROXY_URL\"
export ALL_PROXY=\"$PROXY_URL\"
export NO_PROXY=\"localhost,127.0.0.1,::1\"
exec \"$AGY_BIN\" --proxy-server=\"$PROXY_URL\" --proxy-bypass-list=\"localhost;127.0.0.1;<local>\" \"\$@\"
"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "  [DRY-RUN] Create proxy launcher: $BIN_LAUNCHER"
    else
      mkdir -p "$(dirname "$BIN_LAUNCHER")"
      printf "%s" "$LAUNCHER_CONTENT" > "$BIN_LAUNCHER"
      chmod +x "$BIN_LAUNCHER"
      echo "  [OK]      CLI proxy launcher ready: $BIN_LAUNCHER"
    fi

    if [[ "$OS_NAME" == "Darwin" ]]; then
      MAC_CMD="$HOME/Applications/Antigravity (Proxy).command"
      if [[ "$DRY_RUN" -eq 1 ]]; then
        echo "  [DRY-RUN] Create macOS double-click launcher: $MAC_CMD"
      else
        mkdir -p "$HOME/Applications"
        printf "%s" "$LAUNCHER_CONTENT" > "$MAC_CMD"
        chmod +x "$MAC_CMD"
        echo "  [OK]      macOS launcher ready: $MAC_CMD"
      fi
    else
      DESKTOP_FILE="$HOME/.local/share/applications/antigravity-proxy.desktop"
      if [[ "$DRY_RUN" -eq 1 ]]; then
        echo "  [DRY-RUN] Create Linux desktop entry: $DESKTOP_FILE"
      else
        mkdir -p "$(dirname "$DESKTOP_FILE")"
        cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=Antigravity (Proxy)
Comment=Launch Antigravity with dedicated proxy ($PROXY_URL)
Exec=$BIN_LAUNCHER %U
Terminal=false
Categories=Development;
EOF
        echo "  [OK]      Linux desktop entry ready: $DESKTOP_FILE"
      fi
    fi
  else
    echo "  [SKIP]    Antigravity binary not found; skipped proxy launcher generation"
  fi
else
  echo "  [SKIP]    Antigravity not detected"
fi

# 2. Orca
echo "[2/5] Orca"
if [[ -d "$ORCA_DIR" || -d "/Applications/Orca.app" ]]; then
  ORCA_CFG="$ORCA_DIR/antigravity-chat/config"
  ensure_symlink "$ORCA_CFG/rules" "$RULES_SRC"
  ensure_symlink "$ORCA_CFG/skills" "$SKILLS_SRC"
else
  echo "  [SKIP]    Orca not detected"
fi

# 3. Claude Code
echo "[3/5] Claude Code"
if [[ "$INCLUDE_CLAUDE" -eq 1 || -d "$HOME/.claude" ]] || command -v claude >/dev/null 2>&1; then
  ensure_symlink "$HOME/.claude/rules" "$RULES_SRC"
  ensure_symlink "$HOME/.claude/skills" "$SKILLS_SRC"
  LEGACY_CLAUDE_MD="$HOME/.claude/CLAUDE.md"
  if [[ -L "$LEGACY_CLAUDE_MD" && "$(readlink "$LEGACY_CLAUDE_MD")" == "$RULES_SRC/AGENTS.md" ]]; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "  [DRY-RUN] Remove legacy symlink: $LEGACY_CLAUDE_MD"
    else
      rm "$LEGACY_CLAUDE_MD"
      echo "  [CLEAN]   Removed legacy symlink: $LEGACY_CLAUDE_MD"
    fi
  elif [[ -e "$LEGACY_CLAUDE_MD" || -L "$LEGACY_CLAUDE_MD" ]]; then
    echo "  [MIGRATE] Legacy $LEGACY_CLAUDE_MD found; moving aside to avoid duplicate loading with rules/"
    backup_if_exists "$LEGACY_CLAUDE_MD"
  fi
else
  echo "  [SKIP]    Claude Code not detected. Re-run after installing Claude, or pass --include-claude."
fi

# 4. Magpie
echo "[4/5] Magpie"
MAGPIE_DIR="$HOME/.config/magpie"
if [[ -d "$MAGPIE_DIR" || -n "$(find_magpie_bin)" ]]; then
  if [[ "$SKIP_CONFIGS" -eq 0 ]]; then
    merge_json "$PROFILE_ROOT/configs/magpie/settings.portable.json" "$MAGPIE_DIR/settings.json"
    copy_with_backup "$PROFILE_ROOT/configs/magpie/plugins.json" "$MAGPIE_DIR/plugins.json"
    echo "  [NOTE]    Secrets (providers.json / logins.json) are intentionally NOT managed here."
  fi
else
  echo "  [SKIP]    Magpie not detected"
fi

# 5. Clash Verge Rev
echo "[5/5] Clash Verge Rev"
if [[ -d "$CLASH_DIR" ]]; then
  if [[ "$SKIP_CONFIGS" -eq 0 ]]; then
    copy_with_backup "$PROFILE_ROOT/configs/clash/Merge.yaml" "$CLASH_DIR/profiles/Merge.yaml"
    copy_with_backup "$PROFILE_ROOT/configs/clash/Script.js" "$CLASH_DIR/profiles/Script.js"
    copy_with_backup "$PROFILE_ROOT/configs/clash/dns_config.yaml" "$CLASH_DIR/dns_config.yaml"
    echo "  [NOTE]    Subscriptions (profiles.yaml) are intentionally NOT managed here."
  fi
else
  echo "  [SKIP]    Clash Verge Rev not detected"
fi

echo ""
if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "Done! (DRY-RUN only, nothing was changed)"
else
  echo "Done! All applicable mappings & configs applied."
fi