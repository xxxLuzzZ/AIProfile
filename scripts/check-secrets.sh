#!/usr/bin/env bash
# Pre-push Secret & Privacy Audit for ai-profile (macOS / Linux)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ISSUES=0
SCANNED=0

echo "Scanning $PROFILE_ROOT ..."

HAS_GIT_REPO=0
if command -v git >/dev/null 2>&1 && [[ -d "$PROFILE_ROOT/.git" ]]; then
  HAS_GIT_REPO=1
fi

# 0. Guard against force-added gitignored files (memories, video skills, backups, proxy.local.json)
if [[ "$HAS_GIT_REPO" -eq 1 ]]; then
  while IFS= read -r ti; do
    [[ -n "$ti" && "$ti" != "memorysearch/projects/.keep" ]] || continue
    echo "[FORBIDDEN TRACKED IGNORED] $ti (must stay gitignored)"
    ISSUES=$((ISSUES + 1))
  done < <(git -C "$PROFILE_ROOT" -c core.quotepath=false ls-files -i --exclude-standard --cached 2>/dev/null || true)
fi

PATTERN='(\bsk-(proj-|ant-|live-|test-)?[A-Za-z0-9_-]{20,}|\bAIza[A-Za-z0-9_-]{20,}|\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}|\bAKIA[0-9A-Z]{16}\b|-----BEGIN [A-Z ]*PRIVATE KEY-----|\b(vmess|vless|trojan|ss|ssr|hysteria2?)://|^(proxies|proxy-providers):|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})'

scan_file() {
  local rel="$1"
  local full="$PROFILE_ROOT/$rel"
  [[ -f "$full" ]] || return 0
  SCANNED=$((SCANNED + 1))

  local base
  base="$(basename "$full")"
  case "$base" in
    providers.json|logins.json|plugin-auth.json|codex-portable.json|oauth_creds.json|google_accounts.json|profiles.yaml|verge.yaml|clash-verge.yaml|accounts.json|orca-e2ee-keypair.json|orca-devices.json|.env|*.db|*.sqlite|*.enc|*.key|*.pem|*.p12|*.pyc|*.pyo)
      echo "[FORBIDDEN FILE] $rel"
      ISSUES=$((ISSUES + 1))
      ;;
  esac

  case "$rel" in
    scripts/check-secrets.ps1|scripts/check-secrets.sh|.gitignore)
      return 0
      ;;
  esac

  if grep -nE "$PATTERN" "$full" 2>/dev/null | grep -vE 'example\.(com|org)' | sed "s|^|  $rel:|"; then
    if [[ "${PIPESTATUS[0]}" -eq 0 && "${PIPESTATUS[1]}" -eq 0 ]]; then
      ISSUES=$((ISSUES + 1))
    fi
  fi
}

if [[ "$HAS_GIT_REPO" -eq 1 ]]; then
  while IFS= read -r -d '' rel; do
    scan_file "$rel"
  done < <(git -C "$PROFILE_ROOT" -c core.quotepath=false ls-files -co --exclude-standard -z 2>/dev/null)
else
  while IFS= read -r -d '' f; do
    scan_file "${f#$PROFILE_ROOT/}"
  done < <(find "$PROFILE_ROOT" \( -path "$PROFILE_ROOT/.git" -o -path "$PROFILE_ROOT/memorysearch/projects" -o -path "$PROFILE_ROOT/memorysearch/PROJECTS.md" -o -path "$PROFILE_ROOT/skills-backups" -o -path "$PROFILE_ROOT/skills/remotion-*" -o -path "$PROFILE_ROOT/proxy.local.json" \) -prune -o -type f -print0)
fi

if [[ "$ISSUES" -eq 0 ]]; then
  echo "[PASS] Secret & privacy audit clean! ($SCANNED files scanned)"
  exit 0
else
  echo "[FAIL] Potential secret/privacy issue(s) found! Fix before pushing."
  exit 1
fi