<#
.SYNOPSIS
  Windows AI Profile Sync & Unified Skill Mapper (Idempotent)
.DESCRIPTION
  Maps unified rules/ and skills/ to Antigravity, Orca, Claude Code, and Codex (~/.codex/skills/ai-profile preserving .system),
  merges safe non-secret configs for Antigravity, Magpie, and Clash Verge Rev,
  and generates ONLY the proxy-launched Antigravity shortcut (removing non-proxy duplicates).
  Reads <PROFILE_ROOT>\proxy.local.json if -ProxyUrl is not explicitly passed.
.EXAMPLE
  .\scripts\sync-profile.ps1 -DryRun
  .\scripts\sync-profile.ps1
  .\scripts\sync-profile.ps1 -IncludeClaude
  .\scripts\sync-profile.ps1 -OnlyProxyLauncher -ProxyUrl http://127.0.0.1:7890
#>
[CmdletBinding()]
param(
  [switch]$DryRun,
  [switch]$IncludeClaude,
  [switch]$SkipConfigs,
  [switch]$OnlyProxyLauncher,
  [string]$ProxyUrl = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$ProfileRoot = (Resolve-Path (Split-Path -Parent $PSScriptRoot)).Path
$SkillsSrc   = Join-Path $ProfileRoot 'skills'
$RulesSrc    = Join-Path $ProfileRoot 'rules'
$AgentsSrc   = Join-Path $RulesSrc 'AGENTS.md'
$Timestamp   = Get-Date -Format 'yyyyMMdd-HHmmss'

# Resolve proxy URL: CLI param > proxy.local.json > default http://127.0.0.1:7897
$ProxySource = 'default'
if (-not [string]::IsNullOrWhiteSpace($ProxyUrl)) {
  $ProxySource = 'cli'
} else {
  $localProxyFile = Join-Path $ProfileRoot 'proxy.local.json'
  if (Test-Path -LiteralPath $localProxyFile) {
    try {
      $pj = Get-Content -LiteralPath $localProxyFile -Raw -Encoding UTF8 | ConvertFrom-Json
      if ($pj.url) {
        $ProxyUrl = "$($pj.url)".Trim()
        $ProxySource = 'proxy.local.json'
      } elseif ($pj.port) {
        $h = if ($pj.host) { "$($pj.host)".Trim() } else { '127.0.0.1' }
        $ProxyUrl = "http://${h}:$($pj.port)"
        $ProxySource = 'proxy.local.json'
      }
    } catch {}
  }
  if ([string]::IsNullOrWhiteSpace($ProxyUrl)) {
    $ProxyUrl = 'http://127.0.0.1:7897'
  }
}

Write-Host "=== AI Profile Sync (Windows) ===" -ForegroundColor Cyan
Write-Host "Profile Root : $ProfileRoot"
Write-Host "Proxy URL    : $ProxyUrl ($ProxySource)"
if ($OnlyProxyLauncher) { Write-Host "Scope        : Antigravity Proxy Launcher ONLY" -ForegroundColor Yellow }
if ($DryRun)            { Write-Host "Mode         : DRY-RUN (no files will be modified)" -ForegroundColor Yellow }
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

function Ensure-DirJunction([string]$linkPath, [string]$targetPath, [string]$BackupDir = '') {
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
      [System.IO.Directory]::Delete($linkPath)
    } else {
      if ($BackupDir) {
        $leaf = Split-Path -Leaf $linkPath
        $bak = Join-Path $BackupDir "$leaf.bak-$Timestamp"
        if ($DryRun) {
          Write-Host "  [DRY-RUN] Backup (isolated): $linkPath -> $bak" -ForegroundColor DarkYellow
        } else {
          if (-not (Test-Path -LiteralPath $BackupDir)) {
            New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
          }
          Move-Item -LiteralPath $linkPath -Destination $bak -Force
          Write-Host "  [BACKUP]  $linkPath -> $bak" -ForegroundColor DarkYellow
        }
      } else {
        Backup-ItemIfExists $linkPath
      }
    }
  }

  if ($DryRun) {
    Write-Host "  [DRY-RUN] Create Junction: $linkPath -> $targetPath" -ForegroundColor Cyan
  } else {
    New-Item -ItemType Junction -Path $linkPath -Target $targetPath | Out-Null
    Write-Host "  [LINKED]  $linkPath -> $targetPath" -ForegroundColor Green
  }
}

function Sync-CodexNestedSkillsJunction([string]$srcSkillsDir, [string]$dstSkillsDir, [string]$backupRoot) {
  if (-not (Test-Path -LiteralPath $srcSkillsDir)) {
    Write-Host "  [WARN]    Source skills dir missing: $srcSkillsDir" -ForegroundColor Red
    return
  }
  if (Test-Path -LiteralPath $dstSkillsDir) {
    $dstItem = Get-Item -LiteralPath $dstSkillsDir -Force
    if ($dstItem.LinkType -in @('Junction', 'SymbolicLink')) {
      Write-Host "  [WARN]    $dstSkillsDir is a link ($($dstItem.Target)); skipped nested linking to avoid clobbering .system" -ForegroundColor Yellow
      return
    }
    # Clean up legacy per-skill junctions pointing inside $srcSkillsDir so Codex will not load duplicates
    $srcPrefix = (Normalize-PathStr $srcSkillsDir) + '\'
    Get-ChildItem -LiteralPath $dstSkillsDir -Force -ErrorAction SilentlyContinue | ForEach-Object {
      if ($_.Name -eq 'ai-profile' -or $_.Name -eq '.system') { return }
      if ($_.LinkType -in @('Junction', 'SymbolicLink')) {
        $tgt = ($_.Target | Select-Object -First 1)
        if ($tgt -and (Normalize-PathStr $tgt).StartsWith($srcPrefix)) {
          if ($DryRun) {
            Write-Host "  [DRY-RUN] Remove legacy per-skill link: $($_.FullName) -> $tgt" -ForegroundColor Yellow
          } else {
            [System.IO.Directory]::Delete($_.FullName)
            Write-Host "  [CLEAN]   Removed legacy per-skill link: $($_.FullName)" -ForegroundColor Yellow
          }
        }
      }
    }
  } else {
    if ($DryRun) {
      Write-Host "  [DRY-RUN] Create dir: $dstSkillsDir" -ForegroundColor Gray
    } else {
      New-Item -ItemType Directory -Path $dstSkillsDir -Force | Out-Null
    }
  }

  Ensure-DirJunction (Join-Path $dstSkillsDir 'ai-profile') $srcSkillsDir $backupRoot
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

function Ensure-AntigravityProxyLauncher([string]$agyExe) {
  if (-not $agyExe) {
    Write-Host "  [SKIP]    Antigravity.exe not found; skipped proxy shortcut generation" -ForegroundColor DarkGray
    return
  }
  $launchDir         = Join-Path $env:LOCALAPPDATA 'AntigravityProxy'
  $launchCmd         = Join-Path $launchDir 'launch.cmd'
  $desktopProxyLnk   = Join-Path $env:USERPROFILE 'Desktop\Antigravity (Proxy).lnk'
  $startMenuProxyLnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Antigravity (Proxy).lnk'

  $nonProxyShortcuts = @(
    (Join-Path $env:USERPROFILE 'Desktop\Antigravity.lnk'),
    (Join-Path $env:PUBLIC 'Desktop\Antigravity.lnk'),
    (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Antigravity.lnk')
  )

  $cmdBody = @"
@echo off
set "HTTP_PROXY=$ProxyUrl"
set "HTTPS_PROXY=$ProxyUrl"
set "ALL_PROXY=$ProxyUrl"
set "NO_PROXY=localhost,127.0.0.1,::1"
start "" "$agyExe" --proxy-server=$ProxyUrl --proxy-bypass-list="localhost;127.0.0.1;<local>"
"@
  $lnkArgs = "/c set `"HTTP_PROXY=$ProxyUrl`" && set `"HTTPS_PROXY=$ProxyUrl`" && set `"ALL_PROXY=$ProxyUrl`" && set `"NO_PROXY=localhost,127.0.0.1,::1`" && start `"`" `"$agyExe`" --proxy-server=$ProxyUrl --proxy-bypass-list=`"localhost;127.0.0.1;<local>`""

  if ($DryRun) {
    Write-Host "  [DRY-RUN] Write proxy launcher: $launchCmd" -ForegroundColor Cyan
    Write-Host "  [DRY-RUN] Create/update proxy shortcut: $desktopProxyLnk (Proxy=$ProxyUrl)" -ForegroundColor Cyan
    Write-Host "  [DRY-RUN] Create/update proxy shortcut: $startMenuProxyLnk (Proxy=$ProxyUrl)" -ForegroundColor Cyan
    foreach ($oldLnk in $nonProxyShortcuts) {
      if (Test-Path -LiteralPath $oldLnk) {
        Write-Host "  [DRY-RUN] Remove non-proxy duplicate shortcut: $oldLnk" -ForegroundColor Yellow
      }
    }
    return
  }

  New-Item -ItemType Directory -Path $launchDir -Force | Out-Null
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($launchCmd, ($cmdBody -replace "`r?`n", "`r`n"), $utf8NoBom)

  $wsh = New-Object -ComObject WScript.Shell
  foreach ($lnkPath in @($desktopProxyLnk, $startMenuProxyLnk)) {
    $lnkParent = Split-Path -Parent $lnkPath
    if (-not (Test-Path -LiteralPath $lnkParent)) {
      New-Item -ItemType Directory -Path $lnkParent -Force | Out-Null
    }
    $sc = $wsh.CreateShortcut($lnkPath)
    $sc.TargetPath = "$env:SystemRoot\System32\cmd.exe"
    $sc.Arguments = $lnkArgs
    $sc.IconLocation = "$agyExe,0"
    $sc.WindowStyle = 7
    $sc.Save()
    Write-Host "  [OK]      Proxy shortcut ready: $lnkPath (Proxy=$ProxyUrl)" -ForegroundColor Green
  }

  # Keep ONLY the proxy-launched Antigravity shortcut (do NOT touch Antigravity Tools.lnk)
  foreach ($oldLnk in $nonProxyShortcuts) {
    if (Test-Path -LiteralPath $oldLnk) {
      try {
        Remove-Item -LiteralPath $oldLnk -Force -ErrorAction Stop
        Write-Host "  [CLEAN]   Removed non-proxy duplicate shortcut: $oldLnk" -ForegroundColor DarkYellow
      } catch {
        Write-Host "  [WARN]    Could not remove $oldLnk (may require admin): $($_.Exception.Message)" -ForegroundColor Yellow
      }
    }
  }
}

# Fast path: only update Antigravity proxy launcher (used by set-proxy-port.ps1)
if ($OnlyProxyLauncher) {
  Write-Host "[1/1] Antigravity Proxy Launcher" -ForegroundColor White
  Ensure-AntigravityProxyLauncher (Find-AntigravityExe)
  Write-Host ""
  Write-Host "Done! $(if ($DryRun) { '(DRY-RUN only, nothing was changed)' } else { "Antigravity proxy launcher updated to $ProxyUrl." })" -ForegroundColor Cyan
  exit 0
}

# 1. Antigravity
Write-Host "[1/6] Antigravity" -ForegroundColor White
$agyExe = Find-AntigravityExe
$geminiConfigDir = Join-Path $env:USERPROFILE '.gemini\config'
if ($agyExe -or (Test-Path -LiteralPath (Join-Path $env:USERPROFILE '.gemini'))) {
  Ensure-DirJunction (Join-Path $geminiConfigDir 'rules') $RulesSrc
  Ensure-DirJunction (Join-Path $geminiConfigDir 'skills') $SkillsSrc

  if (-not $SkipConfigs) {
    Merge-JsonFile (Join-Path $ProfileRoot 'configs\antigravity\config.portable.json') (Join-Path $geminiConfigDir 'config.json')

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

  Ensure-AntigravityProxyLauncher $agyExe
} else {
  Write-Host "  [SKIP]    Antigravity not detected" -ForegroundColor DarkGray
}

# 2. Orca
Write-Host "[2/6] Orca" -ForegroundColor White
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
Write-Host "[3/6] Claude Code" -ForegroundColor White
$claudeDir = Join-Path $env:USERPROFILE '.claude'
$claudeCmd = Get-Command claude -ErrorAction SilentlyContinue
if ($IncludeClaude -or (Test-Path -LiteralPath $claudeDir) -or $claudeCmd) {
  Ensure-DirJunction (Join-Path $claudeDir 'skills') $SkillsSrc
  Sync-FileWithBackup $AgentsSrc (Join-Path $claudeDir 'CLAUDE.md')
} else {
  Write-Host "  [SKIP]    Claude Code not detected. Re-run this script after installing Claude, or pass -IncludeClaude." -ForegroundColor DarkGray
}

# 4. Codex (Single nested junction ~/.codex/skills/ai-profile -> skills/ so .system stays untouched & new skills auto-discover)
Write-Host "[4/6] Codex" -ForegroundColor White
$codexDir = Join-Path $env:USERPROFILE '.codex'
$codexSkillsDir = Join-Path $codexDir 'skills'
$codexBackupDir = Join-Path $codexDir 'skills-backup'
Sync-CodexNestedSkillsJunction $SkillsSrc $codexSkillsDir $codexBackupDir
Sync-FileWithBackup $AgentsSrc (Join-Path $codexDir 'AGENTS.md')

# 5. Magpie
Write-Host "[5/6] Magpie" -ForegroundColor White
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

# 6. Clash Verge Rev
Write-Host "[6/6] Clash Verge Rev" -ForegroundColor White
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