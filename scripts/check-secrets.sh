#!/usr/bin/env bash
# Pre-push Secret & Privacy Audit for ai-profile (macOS / Linux)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ISSUES=0

echo "Scanning $PROFILE_ROOT ..."

# 0. Guard against force-added local project memories in git index
if command -v git >/dev/null 2>&1; then
  while IFS= read -r tm; do
    [[ -n "$tm" && "$tm" != "memorysearch/projects/.keep" ]] || continue
    echo "[FORBIDDEN TRACKED MEMORY] $tm (must stay gitignored)"
    ISSUES=$((ISSUES + 1))
  done < <(git -C "$PROFILE_ROOT" ls-files -- "memorysearch/PROJECTS.md" "memorysearch/projects/*" "skills/remotion-*" "proxy.local.json" 2>/dev/null || true)
fi

# 1. Forbidden files
while IFS= read -r -d '' f; do
  base="$(basename "$f")"
  case "$base" in
    providers.json|logins.json|plugin-auth.json|codex-portable.json|oauth_creds.json|google_accounts.json|profiles.yaml|verge.yaml|clash-verge.yaml|accounts.json|orca-e2ee-keypair.json|orca-devices.json|.env|*.db|*.sqlite|*.enc|*.key|*.pem|*.p12|*.pyc)
      echo "[FORBIDDEN FILE] ${f#$PROFILE_ROOT/}"
      ISSUES=$((ISSUES + 1))
      ;;
  esac
done < <(find "$PROFILE_ROOT" \( -path "$PROFILE_ROOT/.git" -o -path "$PROFILE_ROOT/memorysearch/projects" -o -path "$PROFILE_ROOT/memorysearch/PROJECTS.md" -o -path "$PROFILE_ROOT/skills/remotion-*" -o -path "$PROFILE_ROOT/proxy.local.json" \) -prune -o -type f -print0)

# 2. Case-sensitive secret patterns
PATTERN='(\bsk-(proj-|ant-|live-|test-)?[A-Za-z0-9_-]{20,}|\bAIza[A-Za-z0-9_-]{20,}|\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}|\bAKIA[0-9A-Z]{16}\b|-----BEGIN [A-Z ]*PRIVATE KEY-----|\b(vmess|vless|trojan|ss|ssr|hysteria2?)://|^(proxies|proxy-providers):|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})'

if grep -rnE \
  --exclude-dir=.git --exclude-dir=projects --exclude-dir="remotion-*" --exclude="PROJECTS.md" --exclude="proxy.local.json" \
  --exclude="check-secrets.ps1" \
  --exclude="check-secrets.sh" \
  --exclude=".gitignore" \
  "$PATTERN" "$PROFILE_ROOT" | grep -vE 'example\.(com|org)'; then
  ISSUES=$((ISSUES + 1))
fi

if [[ "$ISSUES" -eq 0 ]]; then
  echo "[PASS] Secret & privacy audit clean!"
  exit 0
else
  echo "[FAIL] Potential secret/privacy issue(s) found! Fix before pushing."
  exit 1
fi