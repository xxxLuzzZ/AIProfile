<#
.SYNOPSIS
  Configure per-machine proxy port and immediately refresh Antigravity proxy shortcuts (Windows)
.DESCRIPTION
  Writes <PROFILE_ROOT>\proxy.local.json (gitignored, machine-specific) and runs
  sync-profile.ps1 -OnlyProxyLauncher so Desktop & Start Menu shortcuts and launch.cmd
  use the new port immediately while keeping ONLY the proxy shortcut.
.EXAMPLE
  .\scripts\set-proxy-port.ps1 -Port 7890
  .\scripts\set-proxy-port.ps1
#>
[CmdletBinding()]
param(
  [int]$Port = 0,
  [string]$HostAddr = '127.0.0.1',
  [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$ProfileRoot = (Resolve-Path (Split-Path -Parent $PSScriptRoot)).Path
$LocalCfg    = Join-Path $ProfileRoot 'proxy.local.json'

$currentPort = 7897
$currentHost = $HostAddr
if (Test-Path -LiteralPath $LocalCfg) {
  try {
    $j = Get-Content -LiteralPath $LocalCfg -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($j.port) { $currentPort = [int]$j.port }
    if ($j.host) { $currentHost = "$($j.host)" }
  } catch {}
}

if ($Port -le 0) {
  Write-Host "当前本机代理配置: http://${currentHost}:${currentPort}" -ForegroundColor Cyan
  $inputPort = Read-Host "请输入新的代理端口号 (1-65535，直接回车保持 $currentPort)"
  if ([string]::IsNullOrWhiteSpace($inputPort)) {
    $Port = $currentPort
  } elseif ($inputPort -match '^\d+$') {
    $Port = [int]$inputPort
  } else {
    throw "无效端口号: $inputPort"
  }
}

if ($Port -lt 1 -or $Port -gt 65535) {
  throw "端口号必须在 1 到 65535 之间，当前值: $Port"
}

$proxyUrl = "http://${HostAddr}:${Port}"
$cfgObj = [ordered]@{
  host = $HostAddr
  port = $Port
  url  = $proxyUrl
}

if ($DryRun) {
  Write-Host "[DRY-RUN] Save $LocalCfg -> $proxyUrl" -ForegroundColor Yellow
} else {
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($LocalCfg, ($cfgObj | ConvertTo-Json -Depth 4), $utf8NoBom)
  Write-Host "[SAVED]   $LocalCfg -> $proxyUrl (已被 .gitignore 忽略，仅对本机生效)" -ForegroundColor Green
}

$syncScript = Join-Path $PSScriptRoot 'sync-profile.ps1'
$syncParams = @{
  OnlyProxyLauncher = $true
  ProxyUrl          = $proxyUrl
}
if ($DryRun) { $syncParams['DryRun'] = $true }
& $syncScript @syncParams