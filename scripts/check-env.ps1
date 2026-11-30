<#
.SYNOPSIS
  Windows AI Environment Preflight & Health Check
.DESCRIPTION
  Checks core runtimes (Git, Git Bash, Node/npm/npx, Python, uv, curl, tar, aria2c, rg),
  local proxy connectivity, installed AI clients, Orca managed runtimes (.install-complete.json),
  unified skill/rule links, and memorysearch status.
.EXAMPLE
  .\scripts\check-env.ps1
  .\scripts\check-env.ps1 -ProxyUrl http://127.0.0.1:7897 -CheckNetwork
#>
[CmdletBinding()]
param(
  [string]$ProxyUrl = "",
  [switch]$CheckNetwork
)

$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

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
$missingRequired = [System.Collections.Generic.List[string]]::new()
$warnings        = [System.Collections.Generic.List[string]]::new()
$missingRuntimes = [System.Collections.Generic.List[string]]::new()

function Write-Row([string]$status, [string]$name, [string]$detail) {
  $color = switch ($status) {
    'OK'   { 'Green' }
    'WARN' { 'Yellow' }
    'MISS' { 'Red' }
    'OPT'  { 'DarkGray' }
    default { 'White' }
  }
  Write-Host ("  [{0,-4}] {1,-22} {2}" -f $status, $name, $detail) -ForegroundColor $color
}

function Test-CliTool([string]$exe, [string[]]$verArgs, [string]$label, [bool]$required, [string]$installHint) {
  $cmd = Get-Command $exe -ErrorAction SilentlyContinue
  if (-not $cmd) {
    if ($required) {
      Write-Row 'MISS' $label "未安装 -> 建议: $installHint"
      $missingRequired.Add("$label ($installHint)")
    } else {
      Write-Row 'OPT'  $label "未安装（可选）-> $installHint"
    }
    return
  }
  # Guard against Microsoft Store WindowsApps stub
  if ($cmd.Source -match '\\Microsoft\\WindowsApps\\python3?\.exe$') {
    Write-Row 'WARN' $label "命中 Windows Store 占位符 ($($cmd.Source))，请安装真实 Python 或关闭应用执行别名"
    $warnings.Add("$label 指向 WindowsApps 占位符")
    return
  }
  $global:LASTEXITCODE = 0
  $allOut = @(& $cmd.Source @verArgs 2>&1)
  $ec = $LASTEXITCODE
  $ver = ($allOut | Where-Object { $_ -and "$_".Trim() } | Select-Object -First 1)
  if ($ec -ne 0 -or -not $ver) {
    Write-Row 'WARN' $label "找到 $($cmd.Source) 但执行异常 (exit=$ec)"
    $warnings.Add("$label 执行异常")
  } else {
    Write-Row 'OK' $label ("{0}  ({1})" -f "$ver".Trim(), $cmd.Source)
  }
}

Write-Host "=== AI Environment Health Check (Windows) ===" -ForegroundColor Cyan
Write-Host "OS / Arch    : $([System.Environment]::OSVersion.VersionString) ($env:PROCESSOR_ARCHITECTURE)"
Write-Host "Profile Root : $ProfileRoot"
Write-Host "Proxy URL    : $ProxyUrl"
Write-Host ""

# 1. Core Dev Runtimes & Tools
Write-Host "[1/5] 基础运行环境与命令行工具" -ForegroundColor White
Test-CliTool 'git'      @('--version') 'Git'             $true  'winget install Git.Git'
Test-CliTool 'node'     @('-v')        'Node.js'         $true  'winget install OpenJS.NodeJS.LTS'
Test-CliTool 'npm.cmd'  @('-v')        'npm / npx'       $true  '随 Node.js 一起安装'
Test-CliTool 'python'   @('--version') 'Python 3'        $true  'winget install Python.Python.3.12'
Test-CliTool 'curl.exe' @('--version') 'curl'            $true  'Windows 10/11 内置'
Test-CliTool 'tar'      @('--version') 'tar'             $true  'Windows 10/11 内置'
Test-CliTool 'winget'   @('--version') 'winget'          $false 'Microsoft Store 安装 App Installer'
Test-CliTool 'uv'       @('--version') 'uv (Python/MCP)' $false 'winget install astral-sh.uv'
Test-CliTool 'aria2c'   @('--version') 'aria2c (多线程)' $false 'winget install aria2.aria2'
Test-CliTool 'rg'       @('--version') 'ripgrep (rg)'    $false 'winget install BurntSushi.ripgrep.MSVC'

# Git Bash (needed for memorysearch/scripts/*.sh on Windows)
$gitBash = @(
  "$env:ProgramFiles\Git\bin\bash.exe",
  "$env:ProgramFiles\Git\usr\bin\bash.exe",
  "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($gitBash) {
  Write-Row 'OK' 'Git Bash' "$gitBash（供 memorysearch 脚本使用）"
} else {
  Write-Row 'WARN' 'Git Bash' "未找到 Git Bash，Windows 下运行 memorysearch/*.sh 会失败"
  $warnings.Add("未找到 Git Bash")
}

# Git identity check
$gitName  = git config --global user.name 2>$null
$gitEmail = git config --global user.email 2>$null
if ($gitName -and $gitEmail) {
  Write-Row 'OK' 'Git Identity' "已配置 user.name & user.email"
} else {
  Write-Row 'WARN' 'Git Identity' "未配置全局 user.name / user.email，推送档案前需设置"
  $warnings.Add("未配置 Git 全局 user.name/user.email")
}

# 2. Proxy & Network
Write-Host "`n[2/5] 本地代理与网络连通性" -ForegroundColor White
try {
  $u = [System.Uri]$ProxyUrl
  $tcp = New-Object System.Net.Sockets.TcpClient
  $iar = $tcp.BeginConnect($u.Host, $u.Port, $null, $null)
  $ok  = $iar.AsyncWaitHandle.WaitOne(1500, $false)
  if ($ok -and $tcp.Connected) {
    $tcp.EndConnect($iar)
    Write-Row 'OK' 'Local Proxy Port' "$($u.Host):$($u.Port) 端口已监听"
    if ($CheckNetwork) {
      foreach ($target in @(
        @{ Name = 'GitHub API'; Url = 'https://api.github.com' },
        @{ Name = 'Claude CDN'; Url = 'https://downloads.claude.ai/claude-code-releases/latest' },
        @{ Name = 'Google DL';  Url = 'https://dl.google.com' }
      )) {
        $code = & curl.exe -s -o NUL -w "%{http_code}" --proxy $ProxyUrl --connect-timeout 10 --max-time 15 -H "User-Agent: ai-profile-check/1.0" $target.Url 2>$null
        if ($code -match '^[234]\d\d$') {
          Write-Row 'OK' $target.Name "HTTP $code (via proxy)"
        } else {
          Write-Row 'WARN' $target.Name "访问失败 (code=$code)"
          $warnings.Add("$($target.Name) 经代理访问失败")
        }
      }
    }
  } else {
    Write-Row 'WARN' 'Local Proxy Port' "$($u.Host):$($u.Port) 未监听（请先启动 Clash Verge Rev）"
    $warnings.Add("代理端口 $($u.Host):$($u.Port) 未开启")
  }
  $tcp.Close()
} catch {
  Write-Row 'WARN' 'Local Proxy Port' "代理地址解析失败: $ProxyUrl"
}

# 3. AI Clients
Write-Host "`n[3/5] AI 客户端安装状态" -ForegroundColor White
$clients = @(
  @{ Name = 'Clash Verge Rev'; Paths = @("$env:APPDATA\io.github.clash-verge-rev.clash-verge-rev") },
  @{ Name = 'Orca';            Paths = @("$env:LOCALAPPDATA\Programs\orca\Orca.exe", "$env:APPDATA\orca") },
  @{ Name = 'Antigravity';     Paths = @("$env:LOCALAPPDATA\Programs\antigravity\Antigravity.exe", "$env:ProgramFiles\Antigravity\Antigravity.exe") },
  @{ Name = 'Magpie';          Paths = @("$env:LOCALAPPDATA\Programs\Magpie\magpie.exe", "$env:USERPROFILE\.config\magpie") }
)
foreach ($c in $clients) {
  $hit = $c.Paths | Where-Object { Test-Path $_ } | Select-Object -First 1
  if ($hit) { Write-Row 'OK' $c.Name $hit }
  else      { Write-Row 'MISS' $c.Name "未检测到，请参考 manifest.yaml 官方源安装" }
}
$claudeCli = Get-Command claude -ErrorAction SilentlyContinue
if ($claudeCli) { Write-Row 'OK' 'Claude Code CLI' $claudeCli.Source }
else            { Write-Row 'OPT' 'Claude Code CLI' "未全局安装（可在 Orca 内使用托管版，或 npm i -g @anthropic-ai/claude-code）" }
$codexCli = Get-Command codex -ErrorAction SilentlyContinue
if ($codexCli)  { Write-Row 'OK' 'Codex CLI' $codexCli.Source }
else            { Write-Row 'OPT' 'Codex CLI' "未全局安装（可在 Orca 内使用托管版，或 npm i -g @openai/codex）" }

# 4. Orca Managed Runtimes
Write-Host "`n[4/5] Orca 托管运行时 (agent-runtimes)" -ForegroundColor White
$rtRoot = Join-Path $env:APPDATA 'orca\agent-runtimes'
foreach ($ag in @('claude', 'codex', 'antigravity')) {
  $agDir = Join-Path $rtRoot $ag
  if (-not (Test-Path $agDir)) {
    Write-Row 'MISS' "orca/$ag" "未安装 -> 询问用户后可用 scripts\install-orca-runtimes.ps1 -Agent $ag 安装"
    $missingRuntimes.Add("orca/$ag (未安装)")
    continue
  }
  $validVers = @()
  Get-ChildItem $agDir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $marker = Join-Path $_.FullName '.install-complete.json'
    if (Test-Path $marker) {
      try {
        $j = Get-Content $marker -Raw -Encoding UTF8 | ConvertFrom-Json
        $allMembersOk = $true
        foreach ($m in $j.members) {
          $mp = Join-Path $_.FullName ($m.path -replace '/', '\')
          if (-not (Test-Path $mp) -or ((Get-Item $mp).Length -ne $m.bytes)) { $allMembersOk = $false; break }
        }
        if ($j.version -eq $_.Name -and $j.platform -eq 'win32' -and $allMembersOk) {
          $validVers += $_.Name
        }
      } catch {}
    }
  }
  if ($validVers.Count -gt 0) {
    Write-Row 'OK' "orca/$ag" "已就绪 (版本: $($validVers -join ', '))"
  } else {
    Write-Row 'WARN' "orca/$ag" "目录存在但缺少有效 .install-complete.json -> 可用 install-orca-runtimes.ps1 修复/安装"
    $warnings.Add("orca/$ag 运行时不完整")
    $missingRuntimes.Add("orca/$ag (不完整)")
  }
}

# 5. Unified Skills / Rules Links & memorysearch
Write-Host "`n[5/5] 档案挂载与记忆库状态" -ForegroundColor White
$expectedSkills = (Join-Path $ProfileRoot 'skills').TrimEnd('\').ToLowerInvariant()
$expectedRules  = (Join-Path $ProfileRoot 'rules').TrimEnd('\').ToLowerInvariant()

foreach ($chk in @(
  @{ Name = 'Antigravity skills'; Path = "$env:USERPROFILE\.gemini\config\skills"; Expected = $expectedSkills },
  @{ Name = 'Antigravity rules';  Path = "$env:USERPROFILE\.gemini\config\rules";  Expected = $expectedRules },
  @{ Name = 'Orca skills';        Path = "$env:APPDATA\orca\antigravity-chat\config\skills"; Expected = $expectedSkills },
  @{ Name = 'Orca rules';         Path = "$env:APPDATA\orca\antigravity-chat\config\rules";  Expected = $expectedRules },
  @{ Name = 'Claude skills';      Path = "$env:USERPROFILE\.claude\skills"; Expected = $expectedSkills }
)) {
  if (-not (Test-Path -LiteralPath $chk.Path)) {
    Write-Row 'OPT' $chk.Name "未挂载（运行 scripts\sync-profile.ps1 挂载）"
    continue
  }
  $it = Get-Item -LiteralPath $chk.Path -Force
  $tgt = ($it.Target | Select-Object -First 1)
  $finalTgt = $tgt
  $hops = 0
  while ($finalTgt -and (Test-Path -LiteralPath $finalTgt) -and $hops -lt 4) {
    $next = (Get-Item -LiteralPath $finalTgt -Force).Target | Select-Object -First 1
    if (-not $next) { break }
    $finalTgt = $next
    $hops++
  }
  if ($finalTgt -and $finalTgt.TrimEnd('\').ToLowerInvariant() -eq $chk.Expected) {
    $labelTgt = if ($finalTgt -ne $tgt) { "-> $tgt -> $finalTgt" } else { "-> $tgt" }
    Write-Row 'OK' $chk.Name $labelTgt
  } else {
    Write-Row 'WARN' $chk.Name "当前指向 '$tgt'（非 $ProfileRoot，运行 sync-profile.ps1 切换）"
  }
}

# Codex per-skill junctions & AGENTS.md
$codexSkillsDir = Join-Path $env:USERPROFILE '.codex\skills'
$managedSkills = @(Get-ChildItem -LiteralPath (Join-Path $ProfileRoot 'skills') -Directory -ErrorAction SilentlyContinue | Where-Object {
  ($_.Name -notlike '.*') -and ($_.Name -notlike 'remotion-*') -and (Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md'))
} | Sort-Object Name)
$codexOk = 0
$codexBad = New-Object System.Collections.Generic.List[string]
foreach ($ms in $managedSkills) {
  $linkPath = Join-Path $codexSkillsDir $ms.Name
  $expTgt = $ms.FullName.TrimEnd('\').ToLowerInvariant()
  if (Test-Path -LiteralPath $linkPath) {
    $it = Get-Item -LiteralPath $linkPath -Force
    $tgt = ($it.Target | Select-Object -First 1)
    if ($tgt -and $tgt.TrimEnd('\').ToLowerInvariant() -eq $expTgt) {
      $codexOk++
    } else {
      $codexBad.Add($ms.Name)
    }
  } else {
    $codexBad.Add($ms.Name)
  }
}
if ($managedSkills.Count -gt 0 -and $codexOk -eq $managedSkills.Count) {
  Write-Row 'OK' 'Codex skills' "$codexOk/$($managedSkills.Count) 已按子目录挂载 -> $ProfileRoot\skills (保留 .system)"
} elseif ($codexOk -gt 0) {
  Write-Row 'WARN' 'Codex skills' "仅 $codexOk/$($managedSkills.Count) 已挂载（未挂载: $($codexBad -join ', ') -> 运行 sync-profile.ps1）"
  $warnings.Add('Codex skills 未全部挂载')
} else {
  Write-Row 'OPT' 'Codex skills' "未挂载（运行 scripts\sync-profile.ps1 按子目录挂载）"
}

$codexAgents = Join-Path $env:USERPROFILE '.codex\AGENTS.md'
$srcAgents   = Join-Path $ProfileRoot 'rules\AGENTS.md'
if ((Test-Path -LiteralPath $codexAgents) -and (Test-Path -LiteralPath $srcAgents)) {
  $h1 = (Get-FileHash -LiteralPath $codexAgents -Algorithm SHA256).Hash
  $h2 = (Get-FileHash -LiteralPath $srcAgents -Algorithm SHA256).Hash
  if ($h1 -eq $h2) {
    Write-Row 'OK' 'Codex AGENTS.md' "已同步 ($codexAgents)"
  } else {
    Write-Row 'WARN' 'Codex AGENTS.md' "与档案 rules\AGENTS.md 内容不一致（运行 sync-profile.ps1 同步）"
    $warnings.Add('Codex AGENTS.md 内容不同步')
  }
} else {
  Write-Row 'OPT' 'Codex AGENTS.md' "未同步（运行 scripts\sync-profile.ps1 同步）"
}

# memorysearch semantic venv
$msVenv = Join-Path $env:USERPROFILE '.memsearch-env\Scripts\memsearch.exe'
if (Test-Path $msVenv) {
  Write-Row 'OK' 'memsearch venv' "已安装 ($msVenv)"
} else {
  Write-Row 'OPT' 'memsearch venv' "未安装（可选，仅需语义检索时建 ~/.memsearch-env）"
}

Write-Host ""
if ($missingRequired.Count -eq 0 -and $warnings.Count -eq 0 -and $missingRuntimes.Count -eq 0) {
  Write-Host "[PASS] 所有核心 AI 环境与 Orca 运行时检查项通过！" -ForegroundColor Green
} else {
  if ($missingRequired.Count -gt 0) {
    Write-Host "[ACTION NEEDED] 缺少核心依赖 ($($missingRequired.Count)):" -ForegroundColor Red
    foreach ($m in $missingRequired) { Write-Host "  - $m" -ForegroundColor Red }
  }
  if ($missingRuntimes.Count -gt 0) {
    Write-Host "[CONFIRM INSTALL] 待确认安装的 Orca 托管运行时 ($($missingRuntimes.Count)):" -ForegroundColor Cyan
    foreach ($r in $missingRuntimes) { Write-Host "  - $r" -ForegroundColor Cyan }
  }
  if ($warnings.Count -gt 0) {
    Write-Host "[WARN] 需留意项 ($($warnings.Count)):" -ForegroundColor Yellow
    foreach ($w in $warnings) { Write-Host "  - $w" -ForegroundColor Yellow }
  }
}