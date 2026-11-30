#!/usr/bin/env bash
# macOS / Linux AI Profile Sync & Unified Skill Mapper (Idempotent)
# Usage:
#   ./scripts/sync-profile.sh [--dry-run] [--include-claude] [--skip-configs] [--only-proxy-launcher] [--proxy-url http://127.0.0.1:7897]

set -euo pipefail

DRY_RUN=0
INCLUDE_CLAUDE=0
SKIP_CONFIGS=0
ONLY_PROXY_LAUNCHER=0
PROXY_URL=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --include-claude) INCLUDE_CLAUDE=1; shift ;;
    --skip-configs) SKIP_CONFIGS=1; shift ;;
    --only-proxy-launcher) ONLY_PROXY_LAUNCHER=1; shift ;;
    --proxy-url) PROXY_URL="$2"; shift 2 ;;
    -h|--help)
      echo "Usage: $0 [--dry-run] [--include-claude] [--skip-configs] [--only-proxy-launcher] [--proxy-url URL]"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SKILLS_SRC="$PROFILE_ROOT/skills"
RULES_SRC="$PROFILE_ROOT/rules"
AGENTS_SRC="$RULES_SRC/AGENTS.md"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
OS_NAME="$(uname -s)"

# Resolve proxy URL: CLI > proxy.local.json > default http://127.0.0.1:7897
PROXY_SOURCE="default"
if [[ -n "$PROXY_URL" ]]; then
  PROXY_SOURCE="cli"
elif [[ -f "$PROFILE_ROOT/proxy.local.json" ]]; then
  parsed_url="$(grep -oE '"url"[[:space:]]*:[[:space:]]*"[^"]+"' "$PROFILE_ROOT/proxy.local.json" | sed -E 's/.*"url"[[:space:]]*:[[:space:]]*"([^"]+)"/\1/' | head -n 1 || true)"
  if [[ -n "$parsed_url" ]]; then
    PROXY_URL="$parsed_url"
    PROXY_SOURCE="proxy.local.json"
  fi
fi
PROXY_URL="${PROXY_URL:-http://127.0.0.1:7897}"

echo "=== AI Profile Sync ($OS_NAME) ==="
echo "Profile Root : $PROFILE_ROOT"
echo "Proxy URL    : $PROXY_URL ($PROXY_SOURCE)"
[[ "$ONLY_PROXY_LAUNCHER" -eq 1 ]] && echo "Scope        : Antigravity Proxy Launcher ONLY"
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
  local backup_dir="${3:-}"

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
    if [[ -n "$backup_dir" ]]; then
      local leaf bak
      leaf="$(basename "$link_path")"
      bak="${backup_dir}/${leaf}.bak-${TIMESTAMP}"
      if [[ "$DRY_RUN" -eq 1 ]]; then
        echo "  [DRY-RUN] Backup (isolated): $link_path -> $bak"
      else
        mkdir -p "$backup_dir"
        mv "$link_path" "$bak"
        echo "  [BACKUP]  $link_path -> $bak"
      fi
    else
      backup_if_exists "$link_path"
    fi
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

ensure_antigravity_proxy_launcher() {
  local agy_bin="$1"
  if [[ -z "$agy_bin" ]]; then
    echo "  [SKIP]    Antigravity binary not found; skipped proxy launcher generation"
    return
  fi

  local bin_launcher="$HOME/.local/bin/antigravity-proxy"
  local launcher_content="#!/usr/bin/env bash
export HTTP_PROXY=\"$PROXY_URL\"
export HTTPS_PROXY=\"$PROXY_URL\"
export ALL_PROXY=\"$PROXY_URL\"
export NO_PROXY=\"localhost,127.0.0.1,::1\"
exec \"$agy_bin\" --proxy-server=\"$PROXY_URL\" --proxy-bypass-list=\"localhost;127.0.0.1;<local>\" \"\$@\"
"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "  [DRY-RUN] Create proxy launcher: $bin_launcher (Proxy=$PROXY_URL)"
  else
    mkdir -p "$(dirname "$bin_launcher")"
    printf "%s" "$launcher_content" > "$bin_launcher"
    chmod +x "$bin_launcher"
    echo "  [OK]      CLI proxy launcher ready: $bin_launcher"
  fi

  if [[ "$OS_NAME" == "Darwin" ]]; then
    local mac_cmd="$HOME/Applications/Antigravity (Proxy).command"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "  [DRY-RUN] Create macOS double-click launcher: $mac_cmd"
      [[ -L "$HOME/Desktop/Antigravity" ]] && echo "  [DRY-RUN] Remove non-proxy desktop symlink: $HOME/Desktop/Antigravity"
    else
      mkdir -p "$HOME/Applications"
      printf "%s" "$launcher_content" > "$mac_cmd"
      chmod +x "$mac_cmd"
      echo "  [OK]      macOS proxy launcher ready: $mac_cmd"
      if [[ -L "$HOME/Desktop/Antigravity" ]]; then
        rm -f "$HOME/Desktop/Antigravity"
        echo "  [CLEAN]   Removed non-proxy desktop symlink: $HOME/Desktop/Antigravity"
      fi
    fi
  else
    local desktop_file="$HOME/.local/share/applications/antigravity-proxy.desktop"
    local non_proxy_user_desktop="$HOME/Desktop/Antigravity.desktop"
    local non_proxy_app_override="$HOME/.local/share/applications/antigravity.desktop"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "  [DRY-RUN] Create Linux desktop entry: $desktop_file (Proxy=$PROXY_URL)"
      [[ -f "$non_proxy_user_desktop" ]] && echo "  [DRY-RUN] Remove non-proxy desktop entry: $non_proxy_user_desktop"
      [[ -f "/usr/share/applications/antigravity.desktop" ]] && echo "  [DRY-RUN] Hide system non-proxy entry via $non_proxy_app_override (NoDisplay=true)"
    else
      mkdir -p "$(dirname "$desktop_file")"
      cat > "$desktop_file" <<EOF
[Desktop Entry]
Type=Application
Name=Antigravity (Proxy)
Comment=Launch Antigravity with dedicated proxy ($PROXY_URL)
Exec=$bin_launcher %U
Terminal=false
Categories=Development;
EOF
      echo "  [OK]      Linux proxy desktop entry ready: $desktop_file"
      if [[ -f "$non_proxy_user_desktop" ]]; then
        rm -f "$non_proxy_user_desktop"
        echo "  [CLEAN]   Removed non-proxy desktop shortcut: $non_proxy_user_desktop"
      fi
      if [[ -f "/usr/share/applications/antigravity.desktop" ]]; then
        cat > "$non_proxy_app_override" <<EOF
[Desktop Entry]
Type=Application
Name=Antigravity
NoDisplay=true
EOF
        echo "  [CLEAN]   Hid system non-proxy menu entry (only Antigravity (Proxy) shown)"
      fi
    fi
  fi
}

# Fast path: only update Antigravity proxy launcher
if [[ "$ONLY_PROXY_LAUNCHER" -eq 1 ]]; then
  echo "[1/1] Antigravity Proxy Launcher"
  ensure_antigravity_proxy_launcher "$(find_antigravity_bin)"
  echo ""
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "Done! (DRY-RUN only, nothing was changed)"
  else
    echo "Done! Antigravity proxy launcher updated to $PROXY_URL."
  fi
  exit 0
fi

# Resolve OS-specific app dirs
if [[ "$OS_NAME" == "Darwin" ]]; then
  ORCA_DIR="$HOME/Library/Application Support/orca"
  CLASH_DIR="$HOME/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev"
else
  ORCA_DIR="$HOME/.config/orca"
  CLASH_DIR="$HOME/.config/io.github.clash-verge-rev.clash-verge-rev"
fi

sync_codex_nested_skills_symlink() {
  local src_skills_dir="$1"
  local dst_skills_dir="$2"
  local backup_root="$3"

  if [[ ! -d "$src_skills_dir" ]]; then
    echo "  [WARN]    Source skills dir missing: $src_skills_dir"
    return
  fi
  if [[ -L "$dst_skills_dir" ]]; then
    echo "  [WARN]    $dst_skills_dir is a symlink; skipped nested linking to avoid clobbering .system"
    return
  fi
  if [[ ! -d "$dst_skills_dir" ]]; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "  [DRY-RUN] mkdir -p $dst_skills_dir"
    else
      mkdir -p "$dst_skills_dir"
    fi
  else
    # Clean up legacy per-skill symlinks pointing inside $src_skills_dir to avoid duplicates
    local item name cur
    for item in "$dst_skills_dir"/*; do
      [[ -L "$item" ]] || continue
      name="$(basename "$item")"
      [[ "$name" == "ai-profile" || "$name" == ".system" ]] && continue
      cur="$(readlink "$item")"
      if [[ "$cur" == "$src_skills_dir/"* ]]; then
        if [[ "$DRY_RUN" -eq 1 ]]; then
          echo "  [DRY-RUN] Remove legacy per-skill link: $item -> $cur"
        else
          rm "$item"
          echo "  [CLEAN]   Removed legacy per-skill link: $item"
        fi
      fi
    done
  fi

  ensure_symlink "$dst_skills_dir/ai-profile" "$src_skills_dir" "$backup_root"
}

# 1. Antigravity
echo "[1/6] Antigravity"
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

  ensure_antigravity_proxy_launcher "$AGY_BIN"
else
  echo "  [SKIP]    Antigravity not detected"
fi

# 2. Orca
echo "[2/6] Orca"
if [[ -d "$ORCA_DIR" || -d "/Applications/Orca.app" ]]; then
  ORCA_CFG="$ORCA_DIR/antigravity-chat/config"
  ensure_symlink "$ORCA_CFG/rules" "$RULES_SRC"
  ensure_symlink "$ORCA_CFG/skills" "$SKILLS_SRC"
else
  echo "  [SKIP]    Orca not detected"
fi

# 3. Claude Code
echo "[3/6] Claude Code"
if [[ "$INCLUDE_CLAUDE" -eq 1 || -d "$HOME/.claude" ]] || command -v claude >/dev/null 2>&1; then
  ensure_symlink "$HOME/.claude/skills" "$SKILLS_SRC"
  ensure_symlink "$HOME/.claude/CLAUDE.md" "$AGENTS_SRC"
else
  echo "  [SKIP]    Claude Code not detected. Re-run after installing Claude, or pass --include-claude."
fi

# 4. Codex (Single nested symlink ~/.codex/skills/ai-profile -> skills/ so .system stays untouched & new skills auto-discover)
echo "[4/6] Codex"
sync_codex_nested_skills_symlink "$SKILLS_SRC" "$HOME/.codex/skills" "$HOME/.codex/skills-backup"
ensure_symlink "$HOME/.codex/AGENTS.md" "$AGENTS_SRC"

# 5. Magpie
echo "[5/6] Magpie"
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

# 6. Clash Verge Rev
echo "[6/6] Clash Verge Rev"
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