<#
.SYNOPSIS
  Pre-push Secret & Privacy Audit for ai-profile
.DESCRIPTION
  Scans the repository for forbidden secret files, API keys, tokens, emails,
  proxy subscriptions, or hardcoded personal paths before committing/pushing.
  Exits with code 0 if clean, 1 if any issue is found.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$ProfileRoot = (Resolve-Path (Split-Path -Parent $PSScriptRoot)).Path
$issues = [System.Collections.Generic.List[string]]::new()

# 1. Forbidden file names
$forbiddenNames = @(
  'providers.json', 'logins.json', 'plugin-auth.json', 'codex-portable.json',
  'oauth_creds.json', 'google_accounts.json', 'profiles.yaml', 'verge.yaml',
  'clash-verge.yaml', 'accounts.json', 'orca-e2ee-keypair.json', 'orca-devices.json',
  '.env'
)
$forbiddenExts = @('.db', '.sqlite', '.enc', '.key', '.pem', '.p12', '.pyc', '.pyo')

$hasGitRepo = (Get-Command git -ErrorAction SilentlyContinue) -and (Test-Path -LiteralPath (Join-Path $ProfileRoot '.git'))

# 0. Guard against force-added gitignored files (memories, video skills, backups, proxy.local.json)
if ($hasGitRepo) {
  $trackedIgnored = @(git -C $ProfileRoot -c core.quotepath=false ls-files -i --exclude-standard --cached 2>$null |
    Where-Object { $_ -and ($_ -ne 'memorysearch/projects/.keep') })
  foreach ($ti in $trackedIgnored) {
    $issues.Add("[FORBIDDEN TRACKED IGNORED] $ti (must stay gitignored)")
  }
}

# Build scan list from git (tracked + non-ignored untracked) so .gitignore is the single source of truth
if ($hasGitRepo) {
  $relPaths = @(git -C $ProfileRoot -c core.quotepath=false ls-files -co --exclude-standard 2>$null | Where-Object { $_ })
  $allFiles = @(foreach ($rp in $relPaths) {
    $full = Join-Path $ProfileRoot ($rp -replace '/', '\')
    if (Test-Path -LiteralPath $full -PathType Leaf) {
      Get-Item -LiteralPath $full -Force
    }
  })
} else {
  $allFiles = @(Get-ChildItem -Path $ProfileRoot -Recurse -File -Force |
    Where-Object {
      $_.FullName -notmatch '[\\/]\.git[\\/]' -and
      $_.FullName -notmatch '[\\/]memorysearch[\\/]projects[\\/]' -and
      $_.FullName -notmatch '[\\/]memorysearch[\\/]PROJECTS\.md$' -and
      $_.FullName -notmatch '[\\/]skills-backups[\\/]' -and
      $_.FullName -notmatch '[\\/]skills[\\/]remotion-' -and
      $_.FullName -notmatch '[\\/]proxy\.local\.json$'
    })
}

foreach ($f in $allFiles) {
  $rel = $f.FullName.Substring($ProfileRoot.Length + 1)
  if ($forbiddenNames -contains $f.Name.ToLowerInvariant()) {
    $issues.Add("[FORBIDDEN FILE] $rel")
  }
  if ($forbiddenExts -contains $f.Extension.ToLowerInvariant()) {
    $issues.Add("[FORBIDDEN EXT]  $rel")
  }
}

# 2. Case-sensitive secret/privacy regexes (avoids false positives like /api/users/ or Task-...)
$rules = @(
  @{ Name = 'OpenAI/Anthropic Key'; Pattern = '\bsk-(proj-|ant-|live-|test-)?[A-Za-z0-9_\-]{20,}' },
  @{ Name = 'Google API Key';       Pattern = '\bAIza[A-Za-z0-9_\-]{20,}' },
  @{ Name = 'GitHub Token';         Pattern = '\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}' },
  @{ Name = 'AWS Access Key';       Pattern = '\bAKIA[0-9A-Z]{16}\b' },
  @{ Name = 'Private Key Block';    Pattern = '-----BEGIN [A-Z ]*PRIVATE KEY-----' },
  @{ Name = 'Proxy Node URI';       Pattern = '\b(vmess|vless|trojan|ss|ssr|hysteria2?)://[^\s]+' },
  @{ Name = 'Clash Proxies Block';  Pattern = '^(proxies|proxy-providers)\s*:' },
  @{ Name = 'Hardcoded User Path';  Pattern = '([A-Z]:[/\\]Users[/\\][^/\\\s"''`<>]+|(?<![A-Za-z0-9_])/Users/[^/\s"''`<>]+)' },
  @{ Name = 'Email Address';        Pattern = '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' }
)

$skipSelf = @('scripts\check-secrets.ps1', 'scripts\check-secrets.sh', '.gitignore')

foreach ($f in $allFiles) {
  $rel = $f.FullName.Substring($ProfileRoot.Length + 1)
  if ($skipSelf -contains $rel) { continue }
  if ($f.Length -gt 2MB) { continue }

  $lines = Get-Content -LiteralPath $f.FullName -Encoding UTF8 -ErrorAction SilentlyContinue
  if (-not $lines) { continue }

  for ($i = 0; $i -lt $lines.Count; $i++) {
    $line = $lines[$i]
    foreach ($r in $rules) {
      if ($line -cmatch $r.Pattern) {
        if ($r.Name -eq 'Hardcoded User Path' -and $line -match 'Users[/\\](<|user\b|username\b|your|me\b|data\b|name\b)') { continue }
        if ($r.Name -eq 'Email Address' -and $line -match 'example\.(com|org)') { continue }
        $snippet = $line.Trim()
        if ($snippet.Length -gt 100) { $snippet = $snippet.Substring(0, 100) + '...' }
        $issues.Add("[$($r.Name)] ${rel}:$($i + 1) -> $snippet")
      }
    }
  }
}

if ($issues.Count -eq 0) {
  Write-Host "[PASS] Secret & privacy audit clean! ($($allFiles.Count) files scanned)" -ForegroundColor Green
  exit 0
} else {
  Write-Host "[FAIL] Found $($issues.Count) potential leak(s):" -ForegroundColor Red
  foreach ($iss in $issues) { Write-Host "  $iss" -ForegroundColor Red }
  exit 1
}