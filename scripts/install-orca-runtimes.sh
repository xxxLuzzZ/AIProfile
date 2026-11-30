#!/usr/bin/env bash
# High-Speed Downloader & Offline Importer for Orca Managed Runtimes (macOS / Linux)
# Usage:
#   ./scripts/install-orca-runtimes.sh --show-urls
#   ./scripts/install-orca-runtimes.sh --agent claude [--proxy-url http://127.0.0.1:7897]
#   ./scripts/install-orca-runtimes.sh --agent antigravity --local-file ~/Downloads/agy-acp-server-1.5.2-darwin-arm64.zip

set -euo pipefail

AGENT="all"
SHOW_URLS=0
LOCAL_FILE=""
VERSION=""
PROXY_URL=""
NO_PROXY=0
FORCE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --agent) AGENT="$2"; shift 2 ;;
    --show-urls) SHOW_URLS=1; shift ;;
    --local-file) LOCAL_FILE="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    --proxy-url) PROXY_URL="$2"; shift 2 ;;
    --no-proxy) NO_PROXY=1; shift ;;
    --force) FORCE=1; shift ;;
    -h|--help)
      echo "Usage: $0 [--agent all|claude|codex|antigravity] [--show-urls] [--local-file FILE] [--version VER] [--proxy-url URL] [--no-proxy] [--force]"
      exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

OS_RAW="$(uname -s)"
ARCH_RAW="$(uname -m)"
case "$OS_RAW" in
  Darwin) PLATFORM="darwin"; RUNTIMES_ROOT="$HOME/Library/Application Support/orca/agent-runtimes" ;;
  Linux)  PLATFORM="linux";  RUNTIMES_ROOT="$HOME/.config/orca/agent-runtimes" ;;
  *) echo "Unsupported OS: $OS_RAW" >&2; exit 1 ;;
esac
case "$ARCH_RAW" in
  arm64|aarch64) ARCH="arm64" ;;
  x86_64|amd64)  ARCH="x64" ;;
  *) echo "Unsupported arch: $ARCH_RAW" >&2; exit 1 ;;
esac

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
if [[ -z "$PROXY_URL" && -f "$PROFILE_ROOT/proxy.local.json" ]]; then
  PROXY_URL="$(grep -oE '"url"[[:space:]]*:[[:space:]]*"[^"]+"' "$PROFILE_ROOT/proxy.local.json" | sed -E 's/.*"url"[[:space:]]*:[[:space:]]*"([^"]+)"/\1/' | head -n 1 || true)"
fi
PROXY_URL="${PROXY_URL:-http://127.0.0.1:7897}"
EFFECTIVE_PROXY="$PROXY_URL"
[[ "$NO_PROXY" -eq 1 ]] && EFFECTIVE_PROXY=""

if [[ -n "$LOCAL_FILE" && "$AGENT" == "all" ]]; then
  echo "ERROR: --local-file requires --agent claude|codex|antigravity" >&2
  exit 1
fi

curl_text() {
  local url="$1"
  local args=(-fsSL --connect-timeout 15 --max-time 60 -H "User-Agent: ai-profile-orca-runtime-helper/1.0")
  [[ -n "$EFFECTIVE_PROXY" ]] && args+=(--proxy "$EFFECTIVE_PROXY")
  curl "${args[@]}" "$url"
}

download_fast() {
  local url="$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  if command -v aria2c >/dev/null 2>&1; then
    echo "  [DOWNLOAD] Using aria2c (8 threads): $url"
    local aargs=(-x 8 -s 8 -k 1M -c --allow-overwrite=true -d "$(dirname "$dst")" -o "$(basename "$dst")")
    [[ -n "$EFFECTIVE_PROXY" ]] && aargs+=("--all-proxy=$EFFECTIVE_PROXY")
    aria2c "${aargs[@]}" "$url"
  else
    echo "  [DOWNLOAD] Using curl (resume enabled): $url"
    local cargs=(-fL --retry 3 --retry-delay 2 -C - -o "$dst")
    [[ -n "$EFFECTIVE_PROXY" ]] && cargs+=(--proxy "$EFFECTIVE_PROXY")
    curl "${cargs[@]}" "$url"
  fi
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print tolower($1)}'
  else
    shasum -a 256 "$1" | awk '{print tolower($1)}'
  fi
}

write_marker() {
  local ver_dir="$1" ver="$2" rel_id="$3"
  shift 3
  python3 - "$ver_dir" "$ver" "$rel_id" "$PLATFORM" "$ARCH" "$@" <<'PYEOF'
import json, os, sys
ver_dir, ver, rel_id, plat, arch = sys.argv[1:6]
paths = sys.argv[6:]
members = []
for rel in paths:
    full = os.path.join(ver_dir, *rel.split("/"))
    if not os.path.isfile(full):
        raise SystemExit(f"Missing required member: {full}")
    os.chmod(full, os.stat(full).st_mode | 0o111)
    members.append({"path": rel, "bytes": os.path.getsize(full)})
data = {"releaseId": rel_id.lower(), "version": ver, "platform": plat, "arch": arch, "members": members}
with open(os.path.join(ver_dir, ".install-complete.json"), "w", encoding="utf-8") as f:
    json.dump(data, f, separators=(",", ":"))
print(f"  [MARKER]  Wrote .install-complete.json (version={ver}, members={len(members)})")
PYEOF
}

unpack_archive() {
  local archive="$1" fmt="$2" ver_dir="$3" first_member="$4"
  local tmp
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  if [[ "$fmt" == "zip" ]]; then
    unzip -q -o "$archive" -d "$tmp"
  else
    tar -xzf "$archive" -C "$tmp"
  fi
  local src="$tmp"
  if [[ ! -f "$src/$first_member" ]]; then
    local sub
    sub="$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1 || true)"
    if [[ -n "$sub" && -f "$sub/$first_member" ]]; then
      src="$sub"
    fi
  fi
  rm -rf "$ver_dir"
  mkdir -p "$ver_dir"
  cp -R "$src"/. "$ver_dir"/
}

resolve_and_run() {
  local ag="$1"
  local ver="" url="" sha="" fmt="" bin_name=""
  local -a members=()

  if [[ "$ag" == "claude" ]]; then
    local base="https://downloads.claude.ai/claude-code-releases"
    local plat_key="${PLATFORM}-${ARCH}"
    ver="${VERSION:-$(curl_text "$base/latest" | tr -d '\r\n ')}"
    local manifest_json
    manifest_json="$(curl_text "$base/$ver/manifest.json")"
    read -r bin_name sha < <(python3 -c '
import json, sys
m = json.loads(sys.stdin.read())
p = m["platforms"].get(sys.argv[1])
if not p: raise SystemExit(f"Platform {sys.argv[1]} not found")
print(p["binary"], p["checksum"].lower())
' "$plat_key" <<< "$manifest_json")
    url="$base/$ver/$plat_key/$bin_name"
    fmt="file"
    members=("$bin_name")
  elif [[ "$ag" == "codex" ]]; then
    local target_arch target_os target asset_name api_url
    target_arch="$([[ "$ARCH" == "arm64" ]] && echo aarch64 || echo x86_64)"
    target_os="$([[ "$PLATFORM" == "darwin" ]] && echo apple-darwin || echo unknown-linux-musl)"
    target="${target_arch}-${target_os}"
    asset_name="codex-package-${target}.tar.gz"
    api_url="$([[ -n "$VERSION" ]] && echo "https://api.github.com/repos/openai/codex/releases/tags/rust-v$VERSION" || echo "https://api.github.com/repos/openai/codex/releases/latest")"
    local rel_json
    rel_json="$(curl_text "$api_url")"
    read -r ver url sha < <(python3 -c '
import json, re, sys
r = json.loads(sys.stdin.read())
m = re.match(r"^rust-v(\d+\.\d+\.\d+)$", r.get("tag_name", ""))
if not m: raise SystemExit("Unexpected tag: " + str(r.get("tag_name")))
ver = m.group(1)
asset = next((a for a in r.get("assets", []) if a["name"] == sys.argv[1]), None)
if not asset: raise SystemExit("Asset not found: " + sys.argv[1])
digest = (asset.get("digest") or "")
sha = digest[7:].lower() if digest.startswith("sha256:") else ""
print(ver, asset["browser_download_url"], sha)
' "$asset_name" <<< "$rel_json")
    fmt="tar.gz"
    bin_name="$asset_name"
    if [[ "$PLATFORM" == "linux" ]]; then
      members=("bin/codex" "bin/codex-code-mode-host" "codex-path/rg" "codex-resources/bwrap")
    else
      members=("bin/codex" "bin/codex-code-mode-host" "codex-path/rg")
    fi
  elif [[ "$ag" == "antigravity" ]]; then
    local base="https://dl.google.com/agy-extensions/releases"
    ver="${VERSION:-1.5.2}"
    local subdir arch_str
    subdir="$([[ "$PLATFORM" == "darwin" ]] && echo macos || echo linux)"
    arch_str="$([[ "$ARCH" == "arm64" ]] && echo arm64 || echo x86_64)"
    bin_name="agy-acp-server-${ver}-${PLATFORM}-${arch_str}.zip"
    url="$base/$subdir/$bin_name"
    fmt="zip"
    members=("agy_acp_server.par" "localharness_external")
  fi

  local ver_dir="$RUNTIMES_ROOT/$ag/$ver"
  echo "[$ag]"
  echo "  Version : $ver"
  echo "  URL     : $url"
  [[ -n "$sha" ]] && echo "  SHA-256 : $sha"
  echo "  Dest    : $ver_dir"

  [[ "$SHOW_URLS" -eq 1 ]] && { echo ""; return; }

  if [[ "$FORCE" -eq 0 && -f "$ver_dir/.install-complete.json" ]]; then
    echo "  [SKIP]    Already installed (pass --force to reinstall)"
    echo ""
    return
  fi

  local dl_file="/tmp/orca-runtime-downloads/${ag}-${ver}-${bin_name}"
  download_fast "$url" "$dl_file"
  local actual_sha
  actual_sha="$(sha256_file "$dl_file")"
  if [[ -n "$sha" && "$actual_sha" != "$sha" ]]; then
    echo "ERROR: SHA-256 mismatch! expected=$sha actual=$actual_sha" >&2
    exit 1
  fi
  echo "  [VERIFY]  SHA-256 OK ($actual_sha)"

  if [[ "$fmt" == "file" ]]; then
    mkdir -p "$ver_dir"
    cp "$dl_file" "$ver_dir/$bin_name"
  else
    unpack_archive "$dl_file" "$fmt" "$ver_dir" "${members[0]}"
  fi
  write_marker "$ver_dir" "$ver" "$actual_sha" "${members[@]}"
  echo "  [READY]   $ag $ver installed! Restart Orca to use."
  echo ""
}

echo "=== Orca Runtime Helper ($PLATFORM / $ARCH) ==="
echo "Target Root : $RUNTIMES_ROOT"
echo "Proxy       : ${EFFECTIVE_PROXY:-(Direct / No Proxy)}"
echo ""

if [[ -n "$LOCAL_FILE" ]]; then
  [[ -f "$LOCAL_FILE" ]] || { echo "File not found: $LOCAL_FILE" >&2; exit 1; }
  sha="$(sha256_file "$LOCAL_FILE")"
  if [[ "$AGENT" == "claude" ]]; then
    ver="${VERSION:-$("$LOCAL_FILE" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)}"
    ver_dir="$RUNTIMES_ROOT/claude/$ver"
    mkdir -p "$ver_dir"
    cp "$LOCAL_FILE" "$ver_dir/claude"
    write_marker "$ver_dir" "$ver" "$sha" "claude"
  elif [[ "$AGENT" == "codex" ]]; then
    ver="${VERSION:-$(basename "$LOCAL_FILE" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)}"
    [[ -n "$ver" ]] || { echo "Pass --version for codex offline import" >&2; exit 1; }
    ver_dir="$RUNTIMES_ROOT/codex/$ver"
    unpack_archive "$LOCAL_FILE" "tar.gz" "$ver_dir" "bin/codex"
    if [[ "$PLATFORM" == "linux" ]]; then
      write_marker "$ver_dir" "$ver" "$sha" "bin/codex" "bin/codex-code-mode-host" "codex-path/rg" "codex-resources/bwrap"
    else
      write_marker "$ver_dir" "$ver" "$sha" "bin/codex" "bin/codex-code-mode-host" "codex-path/rg"
    fi
  elif [[ "$AGENT" == "antigravity" ]]; then
    ver="${VERSION:-$(basename "$LOCAL_FILE" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)}"
    ver="${ver:-1.5.2}"
    ver_dir="$RUNTIMES_ROOT/antigravity/$ver"
    unpack_archive "$LOCAL_FILE" "zip" "$ver_dir" "agy_acp_server.par"
    write_marker "$ver_dir" "$ver" "$sha" "agy_acp_server.par" "localharness_external"
  fi
  echo "  [DONE]    Offline import complete -> $ver_dir"
  exit 0
fi

if [[ "$AGENT" == "all" ]]; then
  for a in claude codex antigravity; do resolve_and_run "$a"; done
else
  resolve_and_run "$AGENT"
fi