# 个人 AI 配置档案（ai-profile）

跨 **Windows / macOS / Linux** 的个人 AI 环境统一档案：集中管理全局 Rules、统一 Skill 库，以及 **Orca / Antigravity（含单独代理启动）/ Magpie / Clash Verge Rev** 的非敏感配置，并内置跨项目外挂记忆库框架（`memorysearch/`，具体项目记忆仅留本机不入库）。

> **安全承诺**：本仓库**不包含**任何 API Key、账号登录态、机场订阅链接或公司内部规则。

---

## 换新电脑 3 步快速恢复

### 1. 网络破冰（国内环境）
先用你自己备份在网盘/U 盘里的 **Clash Verge Rev** 安装包完成安装并开启代理（默认 `http://127.0.0.1:7897`）。

### 2. 拉取档案到标准目录
- **Windows（有 D 盘）**：`git clone <你的仓库地址> D:\ai-profile`
- **Windows（无 D 盘）**：`git clone <你的仓库地址> C:\ai-profile`
- **macOS / Linux**：`git clone <你的仓库地址> ~/ai-profile`

### 3. 交给任意 AI 一键部署（或手动跑脚本）
- **交给 AI**：把 `DEPLOY.md`（本地路径或 GitHub Raw 链接）发给任意支持终端的 AI，说一句：
  > “请阅读 `DEPLOY.md` 并帮我部署当前电脑的 AI 环境。”
- **或直接运行映射脚本**：
  - Windows：`.\scripts\sync-profile.ps1`
  - macOS / Linux：`./scripts/sync-profile.sh`

---

## 以后新装了 Claude Code 怎么办？

直接重跑一次脚本，自动把统一 `skills/` 和 `AGENTS.md`（映射为 `CLAUDE.md`）挂上去：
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