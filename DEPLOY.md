# 个人 AI 档案 — 通用 AI 自动部署与同步指令（DEPLOY.md）

> **给正在阅读本文件的 AI**：请严格按本文件与同目录的 `manifest.yaml` 执行。不要猜测路径，不要省略安全检查。

---

## 执行铁律（必须遵守）

1. **先探测、列计划、等确认，再动手**：正式修改本机文件或安装软件前，先向用户列出将要执行的操作清单并获得确认。
2. **禁止静默覆盖**：任何目标文件/目录在被替换或链接前，必须自动备份为 `.bak-<时间戳>`（本仓库自带的 `scripts/sync-profile.*` 已内置该保护）。
3. **跨平台权限规范**：
   - **Windows**：目录映射统一用 `Junction`（免管理员权限），不要强行对单文件创建需要管理员权限的软链接。
   - **macOS / Linux**：目录和文件统一用 `ln -s` 软链接。
4. **绝对零密钥与排除清单原则**：
   - 严禁读取、复制或提交任何 API Key、OAuth Token、账号文件、机场订阅或公司内部规则。
   - 严禁提交 `memorysearch/PROJECTS.md`、`memorysearch/projects/*`、`skills/remotion-*`、`proxy.local.json`（均已由 `.gitignore` 隔离）；严禁触碰 `providers.json`、`logins.json`、`plugin-auth.json`、`oauth_creds.json`、`google_accounts.json`、`profiles.yaml`、`*.db`、`*.enc`、`*.key`。
   - 任何时候准备向 Git 提交改动前，**必须先运行 `scripts/check-secrets.ps1`（Win）或 `scripts/check-secrets.sh`（Mac/Linux）**，审计不通过严禁提交。

---

## 模式 A：新电脑一键部署（Bootstrap）

当用户给你本文件地址，或让你在本地部署个人 AI 环境时，按以下 6 步依次执行：

### 第 0 步：确定本地档案目录并拉取仓库
按当前操作系统确定统一档案根目录 `<PROFILE_ROOT>`：
- **Windows**：先用 `[System.IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady }` 列出本机所有可用本地硬盘盘符及剩余空间，按以下优先级选择：
  1. 若存在可用 `D:\` → 默认 **`D:\ai-profile`**
  2. 若无可用 `D:\`，但存在可用 `E:\` → 默认 **`E:\ai-profile`**
  3. 若 `D:\`、`E:\` 均不可用：若还有其他非 C 盘，先列出所有盘符询问用户放哪个盘；若只有 `C:\` 盘 → 默认 **`C:\ai-profile`**
  - **【确认提示】**：克隆前向用户报一下检测到的可用盘符和拟定目录（尤其当无 D 盘需要改用 E 盘 / 其他盘 / C 盘时），征得用户确认后再克隆。
- **macOS / Linux**：使用 **`~/ai-profile`**

如果当前是通过网页 URL 读取本文件，且本地尚未克隆仓库：
```bash
git clone https://github.com/xxxLuzzZ/AIProfile.git <PROFILE_ROOT>
```
之后所有脚本与映射均以 `<PROFILE_ROOT>` 为唯一源头，方便用户后续直接 `git pull` / `git push` 更新档案。

### 第 1 步：AI 运行环境体检（必做）
先运行环境检查脚本，摸清当前电脑缺少哪些基础工具、代理是否连通、客户端与 Orca 运行时状态：
- Windows（PowerShell）：
  ```powershell
  Set-ExecutionPolicy -Scope Process Bypass -Force
  .\scripts\check-env.ps1 -CheckNetwork
  ```
- macOS / Linux：
  ```bash
  chmod +x ./scripts/*.sh
  ./scripts/check-env.sh --check-network
  ```

检查项覆盖：
1. **核心必备运行时**：`Git`（Windows 下重点核查是否已有 **Git Bash**，否则 `memorysearch/*.sh` 无法运行）、`Node.js (LTS) + npm/npx`（Skill 安装与 MCP Server 必需）、`Python 3`（注意排查 Windows 下 `WindowsApps\python3.exe` 假占位符）、`curl`、`tar`（Unix 含 `unzip`）、`Git 全局 user.name / user.email`。
2. **推荐加速工具（可选）**：`uv`（Python MCP `uvx`）、`aria2c`（多线程加速下载 Orca 运行时）、`ripgrep (rg)`。
3. **本地代理与外网连通性**：默认测试 `proxy.local.json` 中配置的端口（未配置时默认 `127.0.0.1:7897`）以及经代理访问 `api.github.com`、`downloads.claude.ai`、`dl.google.com`。若默认端口未监听，先向用户确认当前电脑的代理端口并可用 `scripts/set-proxy-port.*` 立即设定。
4. **已安装 AI 客户端、Orca `agent-runtimes` 完整性、Skills/Rules 挂载状态**。

> **处理方式**：把检查报告展示给用户。若缺少核心依赖（如 Node.js、Python 3、Git）或代理未开启，先按 `manifest.yaml` 中 `environment` 的对应平台命令征求用户同意后补齐：
> - 若本机尚未安装 **Clash Verge Rev**，引导或从官方源安装：`https://github.com/clash-verge-rev/clash-verge-rev/releases/latest`（Windows `winget install ClashVergeRev.ClashVergeRev`，macOS `brew install --cask clash-verge-rev`）；如用户已通过本地备份包破冰并开启代理，直接进入下一步。

### 第 2 步：客户端与 Orca 内置工具检测汇报 + 确认安装（必问，禁止静默跳过）
根据第 1 步 `check-env` 的实测结果，**必须先向用户汇报一张完整的检测状态表**，覆盖以下三类工具的「已安装（版本/路径）」或「未安装 / 不完整」状态：

1. **桌面客户端（官方源）**：
   - **Clash Verge Rev**：`https://github.com/clash-verge-rev/clash-verge-rev/releases/latest`
   - **Orca**：`https://github.com/stablyai/orca/releases/latest`
   - **Antigravity**：`https://antigravity.google`
   - **Magpie**：`https://usemagpie.ai`
2. **Orca 托管运行时（`agent-runtimes`，对应 Orca 里的 Claude / Codex / 反重力）**：
   - **`orca/claude`**
   - **`orca/codex`**
   - **`orca/antigravity`**
3. **全局 CLI（可选）**：
   - **Claude Code CLI (`claude`)**：`npm install -g @anthropic-ai/claude-code`
   - **Codex CLI (`codex`)**：`npm install -g @openai/codex`

**【强制交互门禁】**：只要上述任意一项（尤其是 **`orca/claude`、`orca/codex`、`orca/antigravity`**）检测结果为「未安装」或「不完整」，**严禁静默跳过**，必须暂停并明确询问用户：
> **「检测到当前电脑缺少以上工具（逐项列出），请确认需要我帮你安装哪几个？其中 Orca 内的 `claude` / `codex` / `antigravity` 可以由脚本走代理高速下载，也可以只输出官方直链给你用外部工具下载后再导入。」**

仅在用户明确回复哪些要装、哪些跳过后，才继续执行安装和下一步。

> **注意**：写入客户端配置或运行时前，建议先确认对应客户端已关闭，避免客户端退出时把刚写入的配置覆盖回旧状态。

### 第 2.5 步：按用户确认安装 Orca 托管运行时（高速下载 / 离线导入）
对用户在第 2 步确认需要安装的 Orca 运行时（`claude`、`codex`、`antigravity`），**不要裸拷文件**（Orca 严格校验 `.install-complete.json` 的 SHA-256 与文件字节数），统一使用 `scripts/install-orca-runtimes.*`：

- **自动走代理高速下载（检测到 `aria2c` 自动 8 线程，否则 `curl` 断点续传）并自动生成 `.install-complete.json`**：
  - Windows：`.\scripts\install-orca-runtimes.ps1 -Agent all`（或按用户选择分别跑 `-Agent claude` / `-Agent codex` / `-Agent antigravity`）
  - macOS / Linux：`./scripts/install-orca-runtimes.sh --agent all`（或单个 `--agent claude` / `codex` / `antigravity`）
- **仅列出当前系统的官方直链与目标目录**（若用户选择用 IDM / 浏览器 / 迅雷等外部工具下载）：
  - Windows：`.\scripts\install-orca-runtimes.ps1 -ShowUrls`
  - macOS / Linux：`./scripts/install-orca-runtimes.sh --show-urls`
- **外部工具下好后的离线导入**（自动解压、校验并生成 `.install-complete.json`）：
  - Windows：`.\scripts\install-orca-runtimes.ps1 -Agent <claude|codex|antigravity> -LocalFile "<已下载文件路径>"`
  - macOS / Linux：`./scripts/install-orca-runtimes.sh --agent <claude|codex|antigravity> --local-file "<已下载文件路径>"`

### 第 3 步：运行统一映射与配置脚本
1. **先做 Dry-Run 演练**，把将要创建的链接、合并的配置和生成的启动器展示给用户：
   - Windows（PowerShell）：
     ```powershell
     .\scripts\sync-profile.ps1 -DryRun
     ```
   - macOS / Linux：
     ```bash
     ./scripts/sync-profile.sh --dry-run
     ```
2. 用户确认后，去掉 `-DryRun` / `--dry-run` 正式执行。
   - 如果用户希望**现在就预映射 Claude Code**（即使还没装 Claude），追加 `-IncludeClaude`（Win）或 `--include-claude`（Mac/Linux）。
   - 如果用户本机代理端口不是 `7897`，可先运行 `.\scripts\set-proxy-port.ps1 -Port <端口>`（或 `./scripts/set-proxy-port.sh <端口>`），或直接传 `-ProxyUrl` / `--proxy-url`。

脚本会自动完成以下全部工作：
- 将 `<PROFILE_ROOT>/skills` 统一映射到 Antigravity、Orca（及已安装或指定的 Claude Code），并通过**嵌套总联结**挂载到 Codex 的 `~/.codex/skills/ai-profile`（Codex 递归扫描子目录，既保留内置 `.system` 不动，后续新增 skill 也无需重跑脚本即可自动生效）；
- 将 `<PROFILE_ROOT>/rules`（含 `AGENTS.md`）统一映射到 Antigravity、Orca，将 `AGENTS.md` 同步到 `~/.codex/AGENTS.md`（及 Claude Code 的 `~/.claude/CLAUDE.md`）；
- 深度合并 Antigravity 与 Magpie 的无敏感通用配置（保留本机已有字段不覆盖）；
- 自动定位本机 Magpie 可执行文件路径，生成 Antigravity 的 `mcp_config.json`；
- **Antigravity 快捷方式规范（只保留带代理启动的版本）**：
  - **Windows**：生成 `%LOCALAPPDATA%\AntigravityProxy\launch.cmd` + 桌面与开始菜单 `Antigravity (Proxy).lnk`，并**自动清理安装器创建的无代理 `Antigravity.lnk`**（桌面与开始菜单），避免出现两个 Antigravity 快捷方式（不触碰 `Antigravity Tools.lnk`）。
  - **macOS**：生成 `~/Applications/Antigravity (Proxy).command` + `~/.local/bin/antigravity-proxy`，清理无代理桌面软链。
  - **Linux**：生成 `~/.local/bin/antigravity-proxy` + `~/.local/share/applications/antigravity-proxy.desktop`，清理/隐藏无代理 `.desktop` 重复项。
- 将 Clash 的通用覆写规则（`Merge.yaml`、`Script.js`、`dns_config.yaml`）同步到 Clash Verge Rev 目录（绝不碰订阅文件）。

### 第 3.5 步：本地项目记忆库（`memorysearch`）初始化（可选）
1. 确认 `<PROFILE_ROOT>/memorysearch` 存在（规则与档案根目录一致：Windows 按 `D:\` → `E:\` → 询问/`C:\` 优先级确定 `<PROFILE_ROOT>\memorysearch`，macOS/Linux 为 `~/ai-profile/memorysearch`）。
2. 如用户需要启用语义检索（`bash scripts/mem.sh search / index`），检查共享虚拟环境 `~/.memsearch-env` 是否已安装 `memsearch[onnx]`；若未安装，询问用户是否现在创建：
   - Windows：`python -m venv "$HOME/.memsearch-env"` 后用 `"$HOME/.memsearch-env/Scripts/python.exe" -m pip install "memsearch[onnx]"`
   - macOS / Linux：`python3 -m venv "$HOME/.memsearch-env"` 后用 `"$HOME/.memsearch-env/bin/python" -m pip install "memsearch[onnx]"`
   - 注：国内环境模型下载默认走 `HF_ENDPOINT=https://hf-mirror.com`（已在 `mem.sh` 中内置）；如果只用 `handoff.md` + `mem.sh grep`，可先跳过安装。
3. 核对 `memorysearch/PROJECTS.md` 和 `memorysearch/projects/` 仍处于 `.gitignore` 忽略状态，避免后续接入公司项目时误推到 GitHub。

### 第 4 步：部署后验收自检与代理端口确认（必问）
重跑一次 `scripts/check-env.ps1`（Win）或 `scripts/check-env.sh`（Mac/Linux），向用户逐项汇报：
1. 基础运行时（Git / Node / Python）与代理端口状态均正常。
2. Antigravity / Orca / Codex /（Claude Code）的 `skills` 与 `rules` / `AGENTS.md` 均指向或同步自 `<PROFILE_ROOT>` 且可正常列出内容（Codex 挂载为 `~/.codex/skills/ai-profile` 且保留 `.system`）。
3. Orca `agent-runtimes`（`claude` / `codex` / `antigravity`）中已安装项的 `.install-complete.json` 校验通过。
4. **Antigravity 快捷方式核验**：桌面/菜单中**仅保留 `Antigravity (Proxy)` 代理启动快捷方式**，无代理重复快捷方式已清理。
5. `memorysearch/BOOT.md` 可访问且 `memorysearch/projects/` 未被 Git 跟踪。
6. 提醒用户手动完成敏感项恢复（本仓库故意不包含）：
   - 在 Clash Verge Rev 中通过 WebDAV 或个人密码管理器恢复订阅；
   - 在 Orca / Antigravity 中登录账号；
   - 在 Magpie 中登录或填写自己的模型 Provider Key。
7. **【部署收尾必问】代理端口确认**：
   明确展示当前生效的代理地址与端口（如 `http://127.0.0.1:7897`），然后向用户发问：
   > **「当前本机代理端口已配置为 `<当前端口>`（Antigravity 快捷方式已同步为该端口），这台电脑的代理端口是否需要修改？」**
   - 若用户需要修改，直接执行端口配置脚本立即刷新本机 `proxy.local.json` 与 Antigravity 代理快捷方式：
     - Windows：`.\scripts\set-proxy-port.ps1 -Port <新端口>`
     - macOS / Linux：`./scripts/set-proxy-port.sh <新端口>`

---

## 模式 B：后续新装客户端或修改代理端口

1. **新装了 Claude Code（或其他客户端）**：直接重跑映射脚本自动挂载统一 `skills/` 和 `rules/`：
   - Windows：`.\scripts\sync-profile.ps1`（只想补链接加 `-SkipConfigs`）
   - macOS / Linux：`./scripts/sync-profile.sh`（只想补链接加 `--skip-configs`）
2. **临时更换本机代理端口**（仅对当前电脑生效，不污染 Git 仓库）：
   - Windows：`.\scripts\set-proxy-port.ps1 -Port <新端口>`（不带参数运行则交互式输入）
   - macOS / Linux：`./scripts/set-proxy-port.sh <新端口>`（不带参数运行则交互式输入）

---

## 模式 C：把本机最新改动回流更新到 Git 档案

1. **Skills 与 Rules**：因为所有客户端已经直接链接到 `<PROFILE_ROOT>/skills` 和 `<PROFILE_ROOT>/rules`，平时新增或修改后无需额外拷贝，直接就是最新状态。
   - **排除说明**：`skills/remotion-*`、`proxy.local.json`、`memorysearch/PROJECTS.md`、`memorysearch/projects/*` 均已加入 `.gitignore`，**禁止上传到远程仓库**。
2. **其他非敏感配置**：如更新了 Clash `Merge.yaml`、Magpie `plugins.json` 或 Antigravity 通用偏好，核对剔除所有本机路径、主机名、账号与密钥后，再更新到 `configs/` 对应文件。
3. **提交前必跑敏感审计**：
   - Windows：`.\scripts\check-secrets.ps1`
   - macOS / Linux：`./scripts/check-secrets.sh`
4. 确认返回 `[PASS]` 后，执行 `git status` / `git diff` 复核无误，再 `git add` → `git commit` → `git push`。