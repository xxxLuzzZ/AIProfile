# 个人 AI 配置档案（ai-profile）

跨 **Windows / macOS / Linux** 的个人 AI 环境统一档案：集中管理全局 Rules（含 `~/.codex/AGENTS.md`）、统一 Skill 库（含 Codex 通过 `~/.codex/skills/ai-profile` 嵌套联结，保留 `.system` 且新增 skill 自动生效），以及 **Orca / Antigravity（含单独代理启动）/ Magpie / Clash Verge Rev** 的非敏感配置，并内置跨项目外挂记忆库框架（`memorysearch/`，具体项目记忆仅留本机不入库）。

> **安全承诺**：本仓库**不包含**任何 API Key、账号登录态、机场订阅链接或公司内部规则。

---

## 换新电脑 3 步快速恢复

### 1. 网络破冰（国内环境）
先用你自己备份在网盘/U 盘里的 **Clash Verge Rev** 安装包完成安装并开启代理（默认 `http://127.0.0.1:7897`）。

### 2. 拉取档案到标准目录
- **Windows（优先 D 盘）**：`git clone https://github.com/xxxLuzzZ/AIProfile.git D:\ai-profile`
- **Windows（无 D 盘有 E 盘）**：`git clone https://github.com/xxxLuzzZ/AIProfile.git E:\ai-profile`
- **Windows（只有 C 盘）**：`git clone https://github.com/xxxLuzzZ/AIProfile.git C:\ai-profile`
- **macOS / Linux**：`git clone https://github.com/xxxLuzzZ/AIProfile.git ~/ai-profile`

### 3. 交给任意 AI 一键部署（或手动跑脚本）
- **交给 AI**：把 `DEPLOY.md`（本地路径或 GitHub Raw 链接）发给任意支持终端的 AI，说一句：
  > 请读取 `https://raw.githubusercontent.com/xxxLuzzZ/AIProfile/main/DEPLOY.md` ，按里面的模式 A 帮我检查并部署当前电脑的 AI 环境。
- **或直接运行映射脚本**：
  - Windows：`.\scripts\sync-profile.ps1`
  - macOS / Linux：`./scripts/sync-profile.sh`

---

## 以后新装了 Claude Code 怎么办？

直接重跑一次脚本，自动把统一 `rules/` 和 `skills/` 挂上去：
- Windows：`.\scripts\sync-profile.ps1 -SkipConfigs`（或加 `-IncludeClaude` 提前预挂）
- macOS / Linux：`./scripts/sync-profile.sh --skip-configs`（或加 `--include-claude`）

---

## 日常更新档案并推送

```powershell
# 1. 提交前必跑安全扫描（防止误传密钥/个人路径）
.\scripts\check-secrets.ps1

# 2. 确认无误后推送
git status
git add .
git commit -m "chore: update skills and configs"
git push
```

---

## 常用工具脚本速查

| 场景 | Windows (PowerShell) | macOS / Linux |
| :--- | :--- | :--- |
| **AI 环境体检**（查 Node / Python / Git / 代理 / 客户端） | `.\scripts\check-env.ps1 -CheckNetwork` | `./scripts/check-env.sh --check-network` |
| **列出 Orca 运行时直链**（Claude / Codex / Antigravity） | `.\scripts\install-orca-runtimes.ps1 -ShowUrls` | `./scripts/install-orca-runtimes.sh --show-urls` |
| **高速下载 Orca 运行时**（支持 `aria2c` 8 线程 / 代理） | `.\scripts\install-orca-runtimes.ps1 -Agent all` | `./scripts/install-orca-runtimes.sh --agent all` |
| **离线导入已下载的包**（自动生成 `.install-complete.json`） | `.\scripts\install-orca-runtimes.ps1 -Agent claude -LocalFile <路径>` | `./scripts/install-orca-runtimes.sh --agent claude --local-file <路径>` |
| **修改本机代理端口**（仅改本机 proxy.local.json 并刷新 Antigravity 快捷方式） | .\scripts\set-proxy-port.ps1 -Port 7890 | ./scripts/set-proxy-port.sh 7890 |
| **一键挂载 Skills/Rules 与配置**（仅保留代理版 Antigravity 快捷方式） | .\scripts\sync-profile.ps1 | ./scripts/sync-profile.sh |
| **推送前防泄露扫描** | `.\scripts\check-secrets.ps1` | `./scripts/check-secrets.sh` |