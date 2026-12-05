---
name: code-skeleton
description: 提取代码文件或目录的紧凑语法骨架（含类名、函数/宏/typedef/struct 签名与精确 [L起-L止] 行号），按函数/类方法/章节名在单文件及跨目录精准切片源码（防行号漂移），以及 0 Token 本地审计项目规则、MCP 底座开销与会话账单。探索中大型代码文件（>200 行）前使用可省 85%~97% Token。
---

# 代码骨架提取、按符号切片与账单透视指南 (code-skeleton / tokless)

读取陌生或中大型文件（`>200` 行）前，先提取 `[L起-L止]` 语法骨架或按符号精准切片，再按需精准读取目标行号区间，避免整份盲读持续推高每轮 `Cache Read`。

> **运行方式**：本技能已将零依赖 `tokless` 运行本体内置在同目录的 `runtime/bin/tokless.js`（与本 `SKILL.md` 同级）。执行时直接用 `node` 调用该脚本即可，无需全局安装，也不受 Windows PowerShell 执行策略限制。

## 1. 定位本地入口脚本

入口文件位于本 `SKILL.md` 所在目录下的 `runtime/bin/tokless.js`：
- Windows 常见路径：`D:\ai-profile\skills\code-skeleton\runtime\bin\tokless.js`（若通过宿主联结路径读取，也可直接将本 `SKILL.md` 路径末尾的 `SKILL.md` 替换为 `runtime/bin/tokless.js`）
- macOS / Linux：`~/ai-profile/skills/code-skeleton/runtime/bin/tokless.js`

下面命令示例统一用 `<TOKLESS>` 代表该绝对路径。

## 2. 常用命令

### 提取代码骨架（探索陌生目录 / 大文件）

```bash
# 全仓文件行数与字数鸟瞰图
node "<TOKLESS>" skeleton <目录> --map

# 目录级签名与 [L起-L止] 行号地图（自动遵守 .gitignore）
node "<TOKLESS>" skeleton <目录> --depth 2 [--exclude third_party]

# 单文件提取函数/类/宏/typedef/结构体签名与行号
node "<TOKLESS>" skeleton <文件路径>
```

### 按符号精准切片（改后防行号漂移 / 跨文件查定义）

- **刚改过中大型文件再看或改附近函数**：行号已挪动，不要靠脑补加减行号或放大区间硬扫，直接按符号切片。
- **只记符号名、不确定在哪个文件**：直接传目录跨文件定位切出源码（多处命中默认切导航清单，加 `--all` 展开全部）。

```bash
# 单文件按函数 / 类方法 / Markdown 章节名切片（-n 附行号）
node "<TOKLESS>" slice "<文件路径>#<符号名>" -n

# 跨目录按符号定位切片
node "<TOKLESS>" slice "<目录>#<符号名>" -n [--depth 3] [--all]
```

### 0 Token 本地账单与项目体检

```bash
# 体检项目常驻规则、Skill、MCP 底座开销与 4x 自定义 Agent 雷区
node "<TOKLESS>" audit project <项目目录>

# Antigravity 会话账单分析（列出最近会话 / 解剖 Top 5 烧钱步 / A-B 对比）
node "<TOKLESS>" audit list --source all
node "<TOKLESS>" audit session latest
node "<TOKLESS>" audit compare latest~1 latest
```

## 3. 推荐读取工作流

1. 陌生模块或 `>200` 行文件：先跑 `skeleton` 拿到 `[L起-L止]`，再传明确行号区间调用文件读取工具（`view_file` / `Read` / `read_file`）。
2. 已定位的明确函数或逻辑块可直接按完整起止行号一次读完；未定位前避免直接整份盲读或用 `1-800` 等泛区间硬扫多个陌生文件。
3. 修改后再回看附近函数，或跨目录查某符号实现时，优先直接用 `slice`。