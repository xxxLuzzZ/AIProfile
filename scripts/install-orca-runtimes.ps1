<#
.SYNOPSIS
  High-Speed Downloader & Offline Importer for Orca Managed Runtimes (Claude / Codex / Antigravity)
.DESCRIPTION
  Solves slow in-app downloads inside Orca. Supports:
    1) Listing exact official download URLs (-ShowUrls) for IDM / browser / Thunder
    2) Fast proxy download via aria2c (multi-thread) or curl.exe + SHA-256 verify + auto .install-complete.json
    3) Offline import (-LocalFile) from a manually downloaded binary/archive + auto .install-complete.json
.EXAMPLE
  .\scripts\install-orca-runtimes.ps1 -ShowUrls
  .\scripts\install-orca-runtimes.ps1 -Agent claude
  .\scripts\install-orca-runtimes.ps1 -Agent all -ProxyUrl http://127.0.0.1:7897
  .\scripts\install-orca-runtimes.ps1 -Agent antigravity -LocalFile "D:\Downloads\agy-acp-server-1.5.2-windows-x86_64.zip"
#>
[CmdletBinding()]
param(
  [ValidateSet('all', 'claude', 'codex', 'antigravity')]
  [string]$Agent = 'all',
  [switch]$ShowUrls,
  [string]$LocalFile = '',
  [string]$Version = '',
  [string]$ProxyUrl = '',
  [switch]$NoProxy,
  [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$Arch = if ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq [System.Runtime.InteropServices.Architecture]::Arm64) { 'arm64' } else { 'x64' }
$RuntimesRoot = Join-Path $env:APPDATA 'orca\agent-runtimes'
$ProfileRoot = (Resolve-Path (Split-Path -Parent $PSScriptRoot)).Path
if ([string]::IsNullOrWhiteSpace($ProxyUrl)) {
  $lp = Join-Path $ProfileRoot 'proxy.local.json'
  if (Test-Path -LiteralPath $lp) {
    try {
      $pj = Get-Content -LiteralPath $lp -Raw -Encoding UTF8 | ConvertFrom-Json
      if ($pj.url) { $ProxyUrl = "$($pj.url)".Trim() }
      elseif ($pj.port) { $ProxyUrl = "http://$(if ($pj.host) { $pj.host } else { '127.0.0.1' }):$($pj.port)" }
    } catch {}
  }
  if ([string]::IsNullOrWhiteSpace($ProxyUrl)) { $ProxyUrl = 'http://127.0.0.1:7897' }
}
$EffectiveProxy = if ($NoProxy) { '' } else { $ProxyUrl }
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

if ($LocalFile -and $Agent -eq 'all') {
  throw "使用 -LocalFile 离线导入时，请用 -Agent 指定单个目标（claude / codex / antigravity）。"
}

function Invoke-CurlText([string]$url) {
  $args = @('-fsSL', '--connect-timeout', '15', '--max-time', '60')
  if ($EffectiveProxy) { $args += @('--proxy', $EffectiveProxy) }
  $args += @('-H', 'User-Agent: ai-profile-orca-runtime-helper/1.0', $url)
  $out = & curl.exe @args 2>&1
  if ($LASTEXITCODE -ne 0) {
    throw "请求失败 ($url): $out"
  }
  return ($out -join "`n")
}

function Download-Fast([string]$url, [string]$dstFile) {
  $parent = Split-Path -Parent $dstFile
  New-Item -ItemType Directory -Path $parent -Force | Out-Null
  $aria = Get-Command aria2c -ErrorAction SilentlyContinue
  if ($aria) {
    Write-Host "  [DOWNLOAD] Using aria2c (8 threads): $url" -ForegroundColor Cyan
    $aArgs = @('-x', '8', '-s', '8', '-k', '1M', '-c', '--allow-overwrite=true', '-d', $parent, '-o', (Split-Path -Leaf $dstFile))
    if ($EffectiveProxy) { $aArgs += "--all-proxy=$EffectiveProxy" }
    $aArgs += $url
    & $aria.Source @aArgs
    if ($LASTEXITCODE -ne 0) { throw "aria2c 下载失败 (exit=$LASTEXITCODE)" }
  } else {
    Write-Host "  [DOWNLOAD] Using curl.exe (resume enabled): $url" -ForegroundColor Cyan
    $cArgs = @('-fL', '--retry', '3', '--retry-delay', '2', '-C', '-', '-o', $dstFile)
    if ($EffectiveProxy) { $cArgs += @('--proxy', $EffectiveProxy) }
    $cArgs += $url
    & curl.exe @cArgs
    if ($LASTEXITCODE -ne 0) { throw "curl.exe 下载失败 (exit=$LASTEXITCODE)" }
  }
}

function Get-Sha256Lower([string]$filePath) {
  return (Get-FileHash -LiteralPath $filePath -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Test-RuntimeInstalled([string]$verDir, [string]$expectedVersion) {
  $marker = Join-Path $verDir '.install-complete.json'
  if (-not (Test-Path -LiteralPath $marker)) { return $false }
  try {
    $j = Get-Content -LiteralPath $marker -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($j.version -ne $expectedVersion -or $j.platform -ne 'win32' -or $j.arch -ne $Arch) { return $false }
    if (-not ($j.releaseId -match '^[a-f0-9]{64}$')) { return $false }
    foreach ($m in $j.members) {
      $fp = Join-Path $verDir ($m.path -replace '/', '\')
      if (-not (Test-Path -LiteralPath $fp) -or ((Get-Item -LiteralPath $fp).Length -ne $m.bytes)) { return $false }
    }
    return $true
  } catch {
    return $false
  }
}

function Write-InstallMarker([string]$verDir, [string]$ver, [string]$releaseId, [string[]]$memberPaths) {
  $members = @()
  foreach ($rel in $memberPaths) {
    $full = Join-Path $verDir ($rel -replace '/', '\')
    if (-not (Test-Path -LiteralPath $full)) {
      throw "缺少必需文件，无法生成 .install-complete.json: $full"
    }
    $members += [ordered]@{
      path  = $rel
      bytes = (Get-Item -LiteralPath $full).Length
    }
  }
  $obj = [ordered]@{
    releaseId = $releaseId.ToLowerInvariant()
    version   = $ver
    platform  = 'win32'
    arch      = $Arch
    members   = $members
  }
  $json = ($obj | ConvertTo-Json -Depth 6 -Compress)
  [System.IO.File]::WriteAllText((Join-Path $verDir '.install-complete.json'), $json, $Utf8NoBom)
  Write-Host "  [MARKER]  已生成 .install-complete.json (version=$ver, members=$($members.Count))" -ForegroundColor Green
}

function Resolve-ClaudeSpec {
  $base = 'https://downloads.claude.ai/claude-code-releases'
  $ver = if ($Version) { $Version } else { (Invoke-CurlText "$base/latest").Trim() }
  $manifest = (Invoke-CurlText "$base/$ver/manifest.json") | ConvertFrom-Json
  $platKey = "win32-$Arch"
  $entry = $manifest.platforms.$platKey
  if (-not $entry) { throw "Claude manifest 中未找到平台 $platKey" }
  return [ordered]@{
    agent      = 'claude'
    version    = $ver
    url        = "$base/$ver/$platKey/$($entry.binary)"
    sha256     = $entry.checksum.ToLowerInvariant()
    bytes      = $entry.size
    format     = 'file'
    binaryName = $entry.binary
    members    = @($entry.binary)
  }
}

function Resolve-CodexSpec {
  $target = if ($Arch -eq 'arm64') { 'aarch64-pc-windows-msvc' } else { 'x86_64-pc-windows-msvc' }
  $assetName = "codex-package-$target.tar.gz"
  $apiUrl = if ($Version) { "https://api.github.com/repos/openai/codex/releases/tags/rust-v$Version" } else { 'https://api.github.com/repos/openai/codex/releases/latest' }
  $rel = (Invoke-CurlText $apiUrl) | ConvertFrom-Json
  if ($rel.tag_name -notmatch '^rust-v(\d+\.\d+\.\d+)$') {
    throw "意外的 Codex tag: $($rel.tag_name)"
  }
  $ver = $Matches[1]
  $asset = $rel.assets | Where-Object { $_.name -eq $assetName } | Select-Object -First 1
  if (-not $asset) { throw "Codex $ver 未找到资产 $assetName" }
  $sha = ''
  if ($asset.PSObject.Properties['digest'] -and $asset.digest -match '^sha256:([a-f0-9]{64})$') {
    $sha = $Matches[1].ToLowerInvariant()
  } else {
    $sumAsset = $rel.assets | Where-Object { $_.name -eq 'codex-package_SHA256SUMS' } | Select-Object -First 1
    if ($sumAsset) {
      $sums = Invoke-CurlText $sumAsset.browser_download_url
      foreach ($line in ($sums -split "`r?`n")) {
        if ($line.Trim() -match '^([a-fA-F0-9]{64})\s+\*?(.+)$' -and $Matches[2].Trim() -eq $assetName) {
          $sha = $Matches[1].ToLowerInvariant()
          break
        }
      }
    }
  }
  return [ordered]@{
    agent      = 'codex'
    version    = $ver
    url        = $asset.browser_download_url
    sha256     = $sha
    bytes      = $asset.size
    format     = 'tar.gz'
    binaryName = $assetName
    members    = @(
      'bin/codex.exe',
      'bin/codex-code-mode-host.exe',
      'codex-path/rg.exe',
      'codex-resources/codex-command-runner.exe',
      'codex-resources/codex-windows-sandbox-setup.exe'
    )
  }
}

function Resolve-AntigravitySpec {
  $base = 'https://dl.google.com/agy-extensions/releases'
  $archWin = if ($Arch -eq 'arm64') { 'arm64' } else { 'x86_64' }
  $platKey = "win32-$Arch"
  $pinnedVer = '1.5.2'
  $pinnedPath = "windows/agy-acp-server-$pinnedVer-windows-$archWin.zip"
  $pinnedSha = ''
  $pinnedBytes = 0

  # Dynamically read pinned version/hash from installed Orca bundle if present
  $chunksDir = "$env:LOCALAPPDATA\Programs\orca\resources\app.asar.unpacked\out\main\chunks"
  if (-not $Version -and (Test-Path -LiteralPath $chunksDir)) {
    $hit = Get-ChildItem $chunksDir -Filter '*.js' -ErrorAction SilentlyContinue |
      Select-String -Pattern 'https://dl\.google\.com/agy-extensions/releases' -List |
      Select-Object -First 1
    if ($hit) {
      $txt = Get-Content -LiteralPath $hit.Path -Raw -Encoding UTF8
      $reVer = '([A-Za-z0-9_$]+)=[`"](\d+\.\d+\.\d+)[`"],[A-Za-z0-9_$]+=[`"]https://dl\.google\.com/agy-extensions/releases[`"]'
      if ($txt -match $reVer) {
        $pinnedVer = $Matches[2]
      }
      $escKey = [regex]::Escape($platKey)
      $reEntry = '"' + $escKey + '":\{path:[`"]([^`"]+)[`"],archive:[`"]([a-f0-9]{64})[`"],archiveBytes:(\d+)'
      if ($txt -match $reEntry) {
        $pinnedPath  = $Matches[1]
        $pinnedSha   = $Matches[2].ToLowerInvariant()
        $pinnedBytes = [int64]$Matches[3]
      } else {
        $pinnedPath = "windows/agy-acp-server-$pinnedVer-windows-$archWin.zip"
      }
    }
  } elseif ($Version) {
    $pinnedVer = $Version
    $pinnedPath = "windows/agy-acp-server-$pinnedVer-windows-$archWin.zip"
  }

  return [ordered]@{
    agent      = 'antigravity'
    version    = $pinnedVer
    url        = "$base/$pinnedPath"
    sha256     = $pinnedSha
    bytes      = $pinnedBytes
    format     = 'zip'
    binaryName = (Split-Path -Leaf $pinnedPath)
    members    = @('agy_acp_server.exe', 'localharness_external.exe')
  }
}

function Unpack-IntoVersionDir([string]$archivePath, [string]$format, [string]$verDir, [string[]]$expectedMembers) {
  $tmpExtract = Join-Path $env:TEMP ("orca_rt_extract_" + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $tmpExtract -Force | Out-Null
  try {
    if ($format -eq 'zip') {
      Expand-Archive -LiteralPath $archivePath -DestinationPath $tmpExtract -Force
    } elseif ($format -eq 'tar.gz') {
      & tar.exe -xzf $archivePath -C $tmpExtract
      if ($LASTEXITCODE -ne 0) { throw "tar 解压失败: $archivePath" }
    } else {
      throw "不支持的归档格式: $format"
    }

    # Unwrap single top-level directory if the expected members sit inside it
    $sourceRoot = $tmpExtract
    $firstMember = $expectedMembers[0] -replace '/', '\'
    if (-not (Test-Path (Join-Path $sourceRoot $firstMember))) {
      $subDirs = @(Get-ChildItem -LiteralPath $tmpExtract -Directory)
      if ($subDirs.Count -eq 1 -and (Test-Path (Join-Path $subDirs[0].FullName $firstMember))) {
        $sourceRoot = $subDirs[0].FullName
      }
    }

    if (Test-Path -LiteralPath $verDir) { Remove-Item -LiteralPath $verDir -Recurse -Force }
    New-Item -ItemType Directory -Path $verDir -Force | Out-Null
    Copy-Item -Path (Join-Path $sourceRoot '*') -Destination $verDir -Recurse -Force
  } finally {
    Remove-Item -LiteralPath $tmpExtract -Recurse -Force -ErrorAction SilentlyContinue
  }
}

function Install-FromLocal([string]$agentName, [string]$filePath) {
  if (-not (Test-Path -LiteralPath $filePath)) { throw "本地文件不存在: $filePath" }
  $absFile = (Resolve-Path -LiteralPath $filePath).Path
  $sha = Get-Sha256Lower $absFile
  $ver = $Version

  if ($agentName -eq 'claude') {
    if (-not $ver) {
      $vOut = (& $absFile --version 2>&1 | Select-Object -First 1)
      if ("$vOut" -match '(\d+\.\d+\.\d+)') { $ver = $Matches[1] }
      else { throw "无法自动识别 claude.exe 版本，请手动传 -Version 例如 2.1.0" }
    }
    $verDir = Join-Path $RuntimesRoot "claude\$ver"
    New-Item -ItemType Directory -Path $verDir -Force | Out-Null
    Copy-Item -LiteralPath $absFile -Destination (Join-Path $verDir 'claude.exe') -Force
    Write-InstallMarker $verDir $ver $sha @('claude.exe')
    Write-Host "  [DONE]    Claude $ver 离线导入完成 -> $verDir" -ForegroundColor Green
    return
  }

  if ($agentName -eq 'codex') {
    $members = @(
      'bin/codex.exe',
      'bin/codex-code-mode-host.exe',
      'codex-path/rg.exe',
      'codex-resources/codex-command-runner.exe',
      'codex-resources/codex-windows-sandbox-setup.exe'
    )
    $tmpDir = Join-Path $env:TEMP ("orca_codex_probe_" + [guid]::NewGuid().ToString('N'))
    try {
      Unpack-IntoVersionDir $absFile 'tar.gz' $tmpDir $members
      if (-not $ver) {
        $pkgJson = Join-Path $tmpDir 'codex-package.json'
        if (Test-Path $pkgJson) {
          $ver = (Get-Content $pkgJson -Raw -Encoding UTF8 | ConvertFrom-Json).version
        }
      }
      if (-not $ver) { throw "无法自动识别 Codex 版本，请手动传 -Version" }
      $verDir = Join-Path $RuntimesRoot "codex\$ver"
      if (Test-Path $verDir) { Remove-Item $verDir -Recurse -Force }
      New-Item -ItemType Directory -Path (Split-Path -Parent $verDir) -Force | Out-Null
      Move-Item -LiteralPath $tmpDir -Destination $verDir -Force
      Write-InstallMarker $verDir $ver $sha $members
      Write-Host "  [DONE]    Codex $ver 离线导入完成 -> $verDir" -ForegroundColor Green
    } finally {
      if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
    return
  }

  if ($agentName -eq 'antigravity') {
    if (-not $ver) {
      if ((Split-Path -Leaf $absFile) -match '(\d+\.\d+\.\d+)') { $ver = $Matches[1] }
      else { $ver = (Resolve-AntigravitySpec).version }
    }
    $members = @('agy_acp_server.exe', 'localharness_external.exe')
    $verDir = Join-Path $RuntimesRoot "antigravity\$ver"
    Unpack-IntoVersionDir $absFile 'zip' $verDir $members
    Write-InstallMarker $verDir $ver $sha $members
    Write-Host "  [DONE]    Antigravity $ver 离线导入完成 -> $verDir" -ForegroundColor Green
  }
}

Write-Host "=== Orca Runtime Helper (Windows / $Arch) ===" -ForegroundColor Cyan
Write-Host "Target Root : $RuntimesRoot"
Write-Host "Proxy       : $(if ($EffectiveProxy) { $EffectiveProxy } else { '(Direct / No Proxy)' })"
Write-Host ""

if ($LocalFile) {
  Install-FromLocal $Agent $LocalFile
  exit 0
}

$targets = if ($Agent -eq 'all') { @('claude', 'codex', 'antigravity') } else { @($Agent) }

foreach ($t in $targets) {
  Write-Host "[$t]" -ForegroundColor White
  $spec = switch ($t) {
    'claude'      { Resolve-ClaudeSpec }
    'codex'       { Resolve-CodexSpec }
    'antigravity' { Resolve-AntigravitySpec }
  }
  $verDir = Join-Path $RuntimesRoot "$t\$($spec.version)"
  $sizeMB = if ($spec.bytes -gt 0) { "$([math]::Round($spec.bytes / 1MB, 1)) MB" } else { 'unknown' }

  Write-Host "  Version : $($spec.version) ($sizeMB)"
  Write-Host "  URL     : $($spec.url)" -ForegroundColor Yellow
  if ($spec.sha256) { Write-Host "  SHA-256 : $($spec.sha256)" -ForegroundColor DarkGray }
  Write-Host "  Dest    : $verDir"

  if ($ShowUrls) {
    Write-Host ""
    continue
  }

  if (-not $Force -and (Test-RuntimeInstalled $verDir $spec.version)) {
    Write-Host "  [SKIP]    已安装且校验完整（加 -Force 可强制重装）" -ForegroundColor Green
    Write-Host ""
    continue
  }

  $dlDir = Join-Path $env:TEMP 'orca-runtime-downloads'
  $dlFile = Join-Path $dlDir ("$t-$($spec.version)-$($spec.binaryName)")
  Download-Fast $spec.url $dlFile

  $actualSha = Get-Sha256Lower $dlFile
  if ($spec.sha256 -and $actualSha -ne $spec.sha256) {
    throw "SHA-256 校验不匹配！期望 $($spec.sha256)，实际 $actualSha（文件保留在 $dlFile）"
  }
  Write-Host "  [VERIFY]  SHA-256 校验通过 ($actualSha)" -ForegroundColor Green

  if ($spec.format -eq 'file') {
    New-Item -ItemType Directory -Path $verDir -Force | Out-Null
    Copy-Item -LiteralPath $dlFile -Destination (Join-Path $verDir $spec.binaryName) -Force
  } else {
    Unpack-IntoVersionDir $dlFile $spec.format $verDir $spec.members
  }

  Write-InstallMarker $verDir $spec.version $actualSha $spec.members
  Write-Host "  [READY]   $t $($spec.version) 已部署完毕！重启 Orca 即可直接识别。" -ForegroundColor Green
  Write-Host ""
}