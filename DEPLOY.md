# 个人 AI 档案 — 通用 AI 自动部署与同步指令（DEPLOY.md）

> **给正在阅读本文件的 AI**：请严格按本文件与同目录的 `manifest.yaml` 执行。不要猜测路径，不要省略安全检查。

---

## 执行铁律（必须遵守）

1. **先探测、列计划、等确认，再动手**：正式修改本机文件或安装软件前，先向用户列出将要执行的操作清单并获得确认。
2. **禁止静默覆盖**：任何目标文件/目录在被替换或链接前，必须自动备份为 `.bak-<时间戳>`（本仓库自带的 `scripts/sync-profile.*` 已内置该保护）。
3. **跨平台权限规范**：
   - **Windows**：目录映射统一用 `Junction`（免管理员权限），不要强行对单文件创建需要管理员权限的软链接。
   - **macOS / Linux**：目录和文件统一用 `ln -s` 软链接。
4. **绝对零密钥原则**：
   - 严禁读取、复制或提交任何 API Key、OAuth Token、账号文件、机场订阅或公司内部规则。
   - 严禁提交 `memorysearch/PROJECTS.md` 与 `memorysearch/projects/*`（本机项目记忆可能含公司内部信息，已由 `.gitignore` 隔离）；严禁触碰 `providers.json`、`logins.json`、`plugin-auth.json`、`oauth_creds.json`、`google_accounts.json`、`profiles.yaml`、`*.db`、`*.enc`、`*.key`。
   - 任何时候准备向 Git 提交改动前，**必须先运行 `scripts/check-secrets.ps1`（Win）或 `scripts/check-secrets.sh`（Mac/Linux）**，审计不通过严禁提交。

---

## 模式 A：新电脑一键部署（Bootstrap）

当用户给你本文件地址，或让你在本地部署个人 AI 环境时，按以下 5 步依次执行：

### 第 0 步：确定本地档案目录并拉取仓库
按当前操作系统确定统一档案根目录 `<PROFILE_ROOT>`：
- **Windows**：检查是否存在 `D:\` 盘。
  - 若存在 `D:\` → 使用 **`D:\ai-profile`**
  - 若不存在 `D:\` → 使用 **`C:\ai-profile`**
- **macOS / Linux**：使用 **`~/ai-profile`**

如果当前是通过网页 URL 读取本文件，且本地尚未克隆仓库：
```bash
git clone <本仓库地址> <PROFILE_ROOT>
```
之后所有脚本与映射均以 `<PROFILE_ROOT>` 为唯一源头，方便用户后续直接 `git pull` / `git push` 更新档案。

### 第 1 步：检查网络代理（Clash Verge Rev）
1. 测试本地代理端口 `127.0.0.1:7897` 是否连通（若用户改用其他端口，先向用户确认实际端口）。
2. 若本机尚未安装 Clash Verge Rev，按 `manifest.yaml` 中的官方地址引导或自动下载安装：
   - 官方仓库：`https://github.com/clash-verge-rev/clash-verge-rev`
   - Releases：`https://github.com/clash-verge-rev/clash-verge-rev/releases/latest`
   - Windows 可用 `winget install ClashVergeRev.ClashVergeRev`；macOS 可用 `brew install --cask clash-verge-rev`。
3. 如用户已自行通过本地备份安装包完成 Clash 破冰并开启代理，直接进入第 2 步。

### 第 2 步：检查并按需下载安装客户端（官方源）
先检测当前机器上哪些客户端已安装、哪些未安装，列出状态并询问用户需要安装哪几个：
- **Orca**：`https://github.com/stablyai/orca/releases/latest`
- **Antigravity**：`https://antigravity.google`
- **Magpie**：`https://usemagpie.ai`
- **Claude Code（可选）**：`npm install -g @anthropic-ai/claude-code`

> **注意**：写入客户端配置前，建议先确认对应客户端已关闭，避免客户端退出时把刚写入的配置覆盖回旧状态。

### 第 3 步：运行统一映射与配置脚本
1. **先做 Dry-Run 演练**，把将要创建的链接、合并的配置和生成的启动器展示给用户：
   - Windows（PowerShell）：
     ```powershell
     Set-ExecutionPolicy -Scope Process Bypass -Force
     .\scripts\sync-profile.ps1 -DryRun
     ```
   - macOS / Linux：
     ```bash
     chmod +x ./scripts/sync-profile.sh ./scripts/check-secrets.sh
     ./scripts/sync-profile.sh --dry-run
     ```
2. 用户确认后，去掉 `-DryRun` / `--dry-run` 正式执行。
   - 如果用户希望**现在就预映射 Claude Code**（即使还没装 Claude），追加 `-IncludeClaude`（Win）或 `--include-claude`（Mac/Linux）。
   - 如果用户本机 Clash 端口不是 `7897`，追加 `-ProxyUrl http://127.0.0.1:<端口>` 或 `--proxy-url http://127.0.0.1:<端口>`。

脚本会自动完成以下全部工作：
- 将 `<PROFILE_ROOT>/skills` 统一映射到 Antigravity、Orca（及已安装或指定的 Claude Code）；
- 将 `<PROFILE_ROOT>/rules`（含 `AGENTS.md`）统一映射到 Antigravity、Orca，并将 `AGENTS.md` 同步为 Claude Code 的 `~/.claude/CLAUDE.md`；
- 深度合并 Antigravity 与 Magpie 的无敏感通用配置（保留本机已有字段不覆盖）；
- 自动定位本机 Magpie 可执行文件路径，生成 Antigravity 的 `mcp_config.json`；
- 生成当前系统专属的 **Antigravity 单独代理启动器**：
  - Windows：`%LOCALAPPDATA%\AntigravityProxy\launch.cmd` + 桌面快捷方式 `Antigravity (Proxy).lnk`
  - macOS：`~/Applications/Antigravity (Proxy).command` + `~/.local/bin/antigravity-proxy`
  - Linux：`~/.local/bin/antigravity-proxy` + `~/.local/share/applications/antigravity-proxy.desktop`
- 将 Clash 的通用覆写规则（`Merge.yaml`、`Script.js`、`dns_config.yaml`）同步到 Clash Verge Rev 目录（绝不碰订阅文件）。

### 第 3.5 步：本地项目记忆库（`memorysearch`）初始化（可选）
1. 确认 `<PROFILE_ROOT>/memorysearch` 存在（规则与档案根目录一致：Windows 有 D 盘为 `D:\ai-profile\memorysearch`，无 D 盘为 `C:\ai-profile\memorysearch`，macOS/Linux 为 `~/ai-profile/memorysearch`）。
2. 如用户需要启用语义检索（`bash scripts/mem.sh search / index`），检查共享虚拟环境 `~/.memsearch-env` 是否已安装 `memsearch[onnx]`；若未安装，询问用户是否现在创建：
   - Windows：`python -m venv "$HOME/.memsearch-env"` 后用 `"$HOME/.memsearch-env/Scripts/python.exe" -m pip install "memsearch[onnx]"`
   - macOS / Linux：`python3 -m venv "$HOME/.memsearch-env"` 后用 `"$HOME/.memsearch-env/bin/python" -m pip install "memsearch[onnx]"`
   - 注：国内环境模型下载默认走 `HF_ENDPOINT=https://hf-mirror.com`（已在 `mem.sh` 中内置）；如果只用 `handoff.md` + `mem.sh grep`，可先跳过安装。
3. 核对 `memorysearch/PROJECTS.md` 和 `memorysearch/projects/` 仍处于 `.gitignore` 忽略状态，避免后续接入公司项目时误推到 GitHub。

### 第 4 步：部署后验收自检
执行以下检查并向用户汇报结果：
1. 核对 Antigravity / Orca /（Claude Code）的 `skills` 与 `rules` 链接均指向 `<PROFILE_ROOT>` 且可正常列出内容。
2. 核对 Antigravity 代理启动器已生成，代理地址与 `NO_PROXY` 列表符合 `configs/antigravity/proxy-launch.yaml`。
3. 核对 memorysearch/BOOT.md 可访问且 memorysearch/projects/ 未被 Git 跟踪。
4. 提醒用户手动完成敏感项恢复（本仓库故意不包含）：
   - 在 Clash Verge Rev 中通过 WebDAV 或个人密码管理器恢复订阅；
   - 在 Orca / Antigravity 中登录账号；
   - 在 Magpie 中登录或填写自己的模型 Provider Key。

---

## 模式 B：后续新装客户端后一键追加映射（如新装 Claude Code）

如果以后安装了 Claude Code（或其他刚装好的客户端），不需要重新跑整个部署流程，直接执行脚本即可自动识别并挂上统一的 `skills/` 和 `rules/`：
- Windows：`.\scripts\sync-profile.ps1`（若只想补链接不动其他配置，加 `-SkipConfigs`）
- macOS / Linux：`./scripts/sync-profile.sh`（若只想补链接，加 `--skip-configs`）

---

## 模式 C：把本机最新改动回流更新到 Git 档案

1. **Skills 与 Rules**：因为所有客户端已经直接链接到 `<PROFILE_ROOT>/skills` 和 `<PROFILE_ROOT>/rules`，平时新增或修改后无需额外拷贝，直接就是最新状态。
2. **其他非敏感配置**：如更新了 Clash `Merge.yaml`、Magpie `plugins.json` 或 Antigravity 通用偏好，核对剔除所有本机路径、主机名、账号与密钥后，再更新到 `configs/` 对应文件。
3. **提交前必跑敏感审计**：
   - Windows：`.\scripts\check-secrets.ps1`
   - macOS / Linux：`./scripts/check-secrets.sh`
4. 确认返回 `[PASS]` 后，执行 `git status` / `git diff` 复核无误，再 `git add` → `git commit` → `git push`。