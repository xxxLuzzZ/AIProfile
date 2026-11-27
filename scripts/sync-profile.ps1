<#
.SYNOPSIS
  Windows AI Profile Sync & Unified Skill Mapper (Idempotent)
.DESCRIPTION
  Maps unified rules/ and skills/ to Antigravity, Orca, and Claude Code,
  merges safe non-secret configs for Antigravity, Magpie, and Clash Verge Rev,
  and generates the dedicated Antigravity proxy launcher.
.EXAMPLE
  .\scripts\sync-profile.ps1 -DryRun
  .\scripts\sync-profile.ps1
  .\scripts\sync-profile.ps1 -IncludeClaude
  .\scripts\sync-profile.ps1 -SkipConfigs -IncludeClaude
#>
[CmdletBinding()]
param(
  [switch]$DryRun,
  [switch]$IncludeClaude,
  [switch]$SkipConfigs,
  [string]$ProxyUrl = "http://127.0.0.1:7897"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ProfileRoot = (Resolve-Path (Split-Path -Parent $PSScriptRoot)).Path
$SkillsSrc   = Join-Path $ProfileRoot 'skills'
$RulesSrc    = Join-Path $ProfileRoot 'rules'
$Timestamp   = Get-Date -Format 'yyyyMMdd-HHmmss'

Write-Host "=== AI Profile Sync (Windows) ===" -ForegroundColor Cyan
Write-Host "Profile Root : $ProfileRoot"
Write-Host "Proxy URL    : $ProxyUrl"
if ($DryRun) { Write-Host "Mode         : DRY-RUN (no files will be modified)" -ForegroundColor Yellow }
Write-Host ""

function Normalize-PathStr([string]$p) {
  if (-not $p) { return "" }
  return $p.TrimEnd('\', '/').ToLowerInvariant()
}

function Backup-ItemIfExists([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) { return }
  $bak = "$path.bak-$Timestamp"
  if ($DryRun) {
    Write-Host "  [DRY-RUN] Backup: $path -> $bak" -ForegroundColor DarkYellow
  } else {
    Move-Item -LiteralPath $path -Destination $bak -Force
    Write-Host "  [BACKUP]  $path -> $bak" -ForegroundColor DarkYellow
  }
}

function Ensure-DirJunction([string]$linkPath, [string]$targetPath) {
  if (-not (Test-Path -LiteralPath $targetPath)) {
    Write-Host "  [WARN]    Source missing: $targetPath" -ForegroundColor Red
    return
  }
  $parent = Split-Path -Parent $linkPath
  if (-not (Test-Path -LiteralPath $parent)) {
    if ($DryRun) {
      Write-Host "  [DRY-RUN] Create parent dir: $parent" -ForegroundColor Gray
    } else {
      New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
  }

  if (Test-Path -LiteralPath $linkPath) {
    $item = Get-Item -LiteralPath $linkPath -Force
    if ($item.LinkType -in @('Junction', 'SymbolicLink')) {
      $currentTarget = ($item.Target | Select-Object -First 1)
      if ((Normalize-PathStr $currentTarget) -eq (Normalize-PathStr $targetPath)) {
        Write-Host "  [OK]      Already linked: $linkPath -> $targetPath" -ForegroundColor Green
        return
      }
      if ($DryRun) {
        Write-Host "  [DRY-RUN] Re-link Junction: $linkPath (was -> $currentTarget) -> $targetPath" -ForegroundColor Yellow
        return
      }
      # Remove old reparse point safely without deleting target contents
      [System.IO.Directory]::Delete($linkPath)
    } else {
      Backup-ItemIfExists $linkPath
    }
  }

  if ($DryRun) {
    Write-Host "  [DRY-RUN] Create Junction: $linkPath -> $targetPath" -ForegroundColor Cyan
  } else {
    New-Item -ItemType Junction -Path $linkPath -Target $targetPath | Out-Null
    Write-Host "  [LINKED]  $linkPath -> $targetPath" -ForegroundColor Green
  }
}

function Sync-FileWithBackup([string]$srcFile, [string]$dstFile) {
  if (-not (Test-Path -LiteralPath $srcFile)) {
    Write-Host "  [WARN]    Source file missing: $srcFile" -ForegroundColor Red
    return
  }
  $parent = Split-Path -Parent $dstFile
  if (-not (Test-Path -LiteralPath $parent)) {
    if (-not $DryRun) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
  }
  if (Test-Path -LiteralPath $dstFile) {
    $srcHash = (Get-FileHash -LiteralPath $srcFile -Algorithm SHA256).Hash
    $dstHash = (Get-FileHash -LiteralPath $dstFile -Algorithm SHA256).Hash
    if ($srcHash -eq $dstHash) {
      Write-Host "  [OK]      Up to date: $dstFile" -ForegroundColor Green
      return
    }
    Backup-ItemIfExists $dstFile
  }
  if ($DryRun) {
    Write-Host "  [DRY-RUN] Copy: $srcFile -> $dstFile" -ForegroundColor Cyan
  } else {
    Copy-Item -LiteralPath $srcFile -Destination $dstFile -Force
    Write-Host "  [COPIED]  $dstFile" -ForegroundColor Green
  }
}

function Merge-Hashtable($base, $overlay) {
  foreach ($key in $overlay.Keys) {
    if ($base.ContainsKey($key) -and ($base[$key] -is [hashtable]) -and ($overlay[$key] -is [hashtable])) {
      Merge-Hashtable $base[$key] $overlay[$key]
    } else {
      $base[$key] = $overlay[$key]
    }
  }
  return $base
}

function ConvertTo-Hashtable($obj) {
  if ($null -eq $obj) { return $null }
  if ($obj -is [System.Collections.IDictionary]) {
    $ht = @{}
    foreach ($k in $obj.Keys) { $ht[$k] = ConvertTo-Hashtable $obj[$k] }
    return $ht
  }
  if ($obj -is [PSCustomObject]) {
    $ht = @{}
    foreach ($p in $obj.PSObject.Properties) { $ht[$p.Name] = ConvertTo-Hashtable $p.Value }
    return $ht
  }
  if ($obj -is [System.Collections.IEnumerable] -and -not ($obj -is [string])) {
    $arr = @()
    foreach ($item in $obj) { $arr += ,(ConvertTo-Hashtable $item) }
    return $arr
  }
  return $obj
}

function Merge-JsonFile([string]$portableFile, [string]$dstFile) {
  if (-not (Test-Path -LiteralPath $portableFile)) { return }
  $overlayObj = ConvertTo-Hashtable (Get-Content -LiteralPath $portableFile -Raw -Encoding UTF8 | ConvertFrom-Json)

  if (-not (Test-Path -LiteralPath $dstFile)) {
    Sync-FileWithBackup $portableFile $dstFile
    return
  }

  $existingObj = ConvertTo-Hashtable (Get-Content -LiteralPath $dstFile -Raw -Encoding UTF8 | ConvertFrom-Json)
  $merged = Merge-Hashtable $existingObj $overlayObj
  $jsonOut = $merged | ConvertTo-Json -Depth 16

  if ($DryRun) {
    Write-Host "  [DRY-RUN] Deep-merge JSON: $portableFile -> $dstFile (preserving local keys)" -ForegroundColor Cyan
  } else {
    Backup-ItemIfExists $dstFile
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($dstFile, $jsonOut, $utf8NoBom)
    Write-Host "  [MERGED]  $dstFile" -ForegroundColor Green
  }
}

function Find-AntigravityExe {
  $candidates = @(
    "$env:LOCALAPPDATA\Programs\antigravity\Antigravity.exe",
    "$env:ProgramFiles\Antigravity\Antigravity.exe"
  )
  foreach ($c in $candidates) { if (Test-Path -LiteralPath $c) { return $c } }
  $cmd = Get-Command antigravity -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  return $null
}

function Find-MagpieExe {
  $candidates = @(
    "$env:LOCALAPPDATA\Programs\Magpie\magpie.exe",
    "$env:ProgramFiles\Magpie\magpie.exe"
  )
  foreach ($c in $candidates) { if (Test-Path -LiteralPath $c) { return $c } }
  $cmd = Get-Command magpie -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  return $null
}

# 1. Antigravity
Write-Host "[1/5] Antigravity" -ForegroundColor White
$agyExe = Find-AntigravityExe
$geminiConfigDir = Join-Path $env:USERPROFILE '.gemini\config'
if ($agyExe -or (Test-Path -LiteralPath (Join-Path $env:USERPROFILE '.gemini'))) {
  Ensure-DirJunction (Join-Path $geminiConfigDir 'rules') $RulesSrc
  Ensure-DirJunction (Join-Path $geminiConfigDir 'skills') $SkillsSrc

  if (-not $SkipConfigs) {
    Merge-JsonFile (Join-Path $ProfileRoot 'configs\antigravity\config.portable.json') (Join-Path $geminiConfigDir 'config.json')

    # Render MCP config if Magpie is installed
    $magpieExe = Find-MagpieExe
    $mcpTpl = Join-Path $ProfileRoot 'configs\antigravity\mcp_config.template.json'
    $mcpDst = Join-Path $geminiConfigDir 'mcp_config.json'
    if ($magpieExe -and (Test-Path -LiteralPath $mcpTpl)) {
      $escapedMagpie = $magpieExe.Replace('\', '\\')
      $rendered = (Get-Content -LiteralPath $mcpTpl -Raw -Encoding UTF8).Replace('{{MAGPIE_BIN}}', $escapedMagpie)
      $tmpFile = Join-Path $env:TEMP "mcp_rendered_$Timestamp.json"
      $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
      [System.IO.File]::WriteAllText($tmpFile, $rendered, $utf8NoBom)
      try {
        Merge-JsonFile $tmpFile $mcpDst
      } finally {
        Remove-Item -LiteralPath $tmpFile -Force -ErrorAction SilentlyContinue
      }
    } else {
      Write-Host "  [SKIP]    Magpie binary not found; skipped MCP magpie-artifacts wiring" -ForegroundColor DarkGray
    }
  }

  # Dedicated Proxy Launcher
  if ($agyExe) {
    $launchDir = Join-Path $env:LOCALAPPDATA 'AntigravityProxy'
    $launchCmd = Join-Path $launchDir 'launch.cmd'
    $shortcutPath = Join-Path $env:USERPROFILE 'Desktop\Antigravity (Proxy).lnk'
    $cmdBody = @"
@echo off
set "HTTP_PROXY=$ProxyUrl"
set "HTTPS_PROXY=$ProxyUrl"
set "ALL_PROXY=$ProxyUrl"
set "NO_PROXY=localhost,127.0.0.1,::1"
start "" "$agyExe" --proxy-server=$ProxyUrl --proxy-bypass-list="localhost;127.0.0.1;<local>"
"@
    if ($DryRun) {
      Write-Host "  [DRY-RUN] Write proxy launcher: $launchCmd" -ForegroundColor Cyan
      Write-Host "  [DRY-RUN] Create desktop shortcut: $shortcutPath (Proxy=$ProxyUrl)" -ForegroundColor Cyan
    } else {
      New-Item -ItemType Directory -Path $launchDir -Force | Out-Null
      $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
      [System.IO.File]::WriteAllText($launchCmd, ($cmdBody -replace "`r?`n", "`r`n"), $utf8NoBom)
      $wsh = New-Object -ComObject WScript.Shell
      $sc = $wsh.CreateShortcut($shortcutPath)
      $sc.TargetPath = "$env:SystemRoot\System32\cmd.exe"
      $sc.Arguments = "/c set `"HTTP_PROXY=$ProxyUrl`" && set `"HTTPS_PROXY=$ProxyUrl`" && set `"ALL_PROXY=$ProxyUrl`" && set `"NO_PROXY=localhost,127.0.0.1,::1`" && start `"`" `"$agyExe`" --proxy-server=$ProxyUrl --proxy-bypass-list=`"localhost;127.0.0.1;<local>`""
      $sc.IconLocation = "$agyExe,0"
      $sc.WindowStyle = 7
      $sc.Save()
      Write-Host "  [OK]      Proxy launcher & desktop shortcut ready: $shortcutPath" -ForegroundColor Green
    }
  } else {
    Write-Host "  [SKIP]    Antigravity.exe not found; skipped proxy shortcut generation" -ForegroundColor DarkGray
  }
} else {
  Write-Host "  [SKIP]    Antigravity not detected" -ForegroundColor DarkGray
}

# 2. Orca
Write-Host "[2/5] Orca" -ForegroundColor White
$orcaAppDir = Join-Path $env:APPDATA 'orca'
$orcaExe = Join-Path $env:LOCALAPPDATA 'Programs\orca\Orca.exe'
if ((Test-Path -LiteralPath $orcaAppDir) -or (Test-Path -LiteralPath $orcaExe)) {
  $orcaCfg = Join-Path $orcaAppDir 'antigravity-chat\config'
  Ensure-DirJunction (Join-Path $orcaCfg 'rules') $RulesSrc
  Ensure-DirJunction (Join-Path $orcaCfg 'skills') $SkillsSrc
} else {
  Write-Host "  [SKIP]    Orca not detected" -ForegroundColor DarkGray
}

# 3. Claude Code (Optional / Future-proof)
Write-Host "[3/5] Claude Code" -ForegroundColor White
$claudeDir = Join-Path $env:USERPROFILE '.claude'
$claudeCmd = Get-Command claude -ErrorAction SilentlyContinue
if ($IncludeClaude -or (Test-Path -LiteralPath $claudeDir) -or $claudeCmd) {
  Ensure-DirJunction (Join-Path $claudeDir 'rules') $RulesSrc
  Ensure-DirJunction (Join-Path $claudeDir 'skills') $SkillsSrc
  $legacyClaudeMd = Join-Path $claudeDir 'CLAUDE.md'
  if (Test-Path -LiteralPath $legacyClaudeMd) {
    Write-Host "  [MIGRATE] Legacy $legacyClaudeMd found; moving aside to avoid duplicate loading with rules/" -ForegroundColor Yellow
    Backup-ItemIfExists $legacyClaudeMd
  }
} else {
  Write-Host "  [SKIP]    Claude Code not detected. Re-run this script after installing Claude, or pass -IncludeClaude." -ForegroundColor DarkGray
}

# 4. Magpie
Write-Host "[4/5] Magpie" -ForegroundColor White
$magpieDir = Join-Path $env:USERPROFILE '.config\magpie'
$magpieExeCheck = Find-MagpieExe
if ((Test-Path -LiteralPath $magpieDir) -or $magpieExeCheck) {
  if (-not $SkipConfigs) {
    Merge-JsonFile (Join-Path $ProfileRoot 'configs\magpie\settings.portable.json') (Join-Path $magpieDir 'settings.json')
    Sync-FileWithBackup (Join-Path $ProfileRoot 'configs\magpie\plugins.json') (Join-Path $magpieDir 'plugins.json')
    Write-Host "  [NOTE]    Secrets (providers.json / logins.json) are intentionally NOT managed here." -ForegroundColor DarkGray
  } else {
    Write-Host "  [SKIP]    Skipped config sync (-SkipConfigs)" -ForegroundColor DarkGray
  }
} else {
  Write-Host "  [SKIP]    Magpie not detected" -ForegroundColor DarkGray
}

# 5. Clash Verge Rev
Write-Host "[5/5] Clash Verge Rev" -ForegroundColor White
$clashDir = Join-Path $env:APPDATA 'io.github.clash-verge-rev.clash-verge-rev'
if (Test-Path -LiteralPath $clashDir) {
  if (-not $SkipConfigs) {
    Sync-FileWithBackup (Join-Path $ProfileRoot 'configs\clash\Merge.yaml') (Join-Path $clashDir 'profiles\Merge.yaml')
    Sync-FileWithBackup (Join-Path $ProfileRoot 'configs\clash\Script.js') (Join-Path $clashDir 'profiles\Script.js')
    Sync-FileWithBackup (Join-Path $ProfileRoot 'configs\clash\dns_config.yaml') (Join-Path $clashDir 'dns_config.yaml')
    Write-Host "  [NOTE]    Subscriptions (profiles.yaml) are intentionally NOT managed here." -ForegroundColor DarkGray
  } else {
    Write-Host "  [SKIP]    Skipped config sync (-SkipConfigs)" -ForegroundColor DarkGray
  }
} else {
  Write-Host "  [SKIP]    Clash Verge Rev not detected" -ForegroundColor DarkGray
}

Write-Host ""
Write-Host "Done! $(if ($DryRun) { '(DRY-RUN only, nothing was changed)' } else { 'All applicable mappings & configs applied.' })" -ForegroundColor Cyan