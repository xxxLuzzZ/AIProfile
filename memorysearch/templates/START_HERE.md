# 项目记忆目录

> **项目代码不在这里。** 代码路径见同目录的 `PROJECT_ROOT`（一行绝对路径）。
> 记忆库总入口位于上一级全局目录：`../../BOOT.md`（即 `<MEM_ROOT>/BOOT.md`：Windows 有 D 盘为 `D:/ai-profile/memorysearch/BOOT.md`，无 D 盘为 `C:/ai-profile/memorysearch/BOOT.md`，macOS/Linux 为 `~/ai-profile/memorysearch/BOOT.md`）。
> 最后核对：2026-11-27

## 本目录有什么

| 文件 | 内容 |
|---|---|
| `README.md` | 项目是什么、怎么跑起来、范围边界 |
| `ARCHITECTURE.md` | 目录地图、函数与行号、数据流、**全部已知的坑** |
| `DECISIONS.md` | 技术决策与理由（防止反复推翻） |
| `CONVENTIONS.md` | 本项目硬规则 |
| `handoff.md` | 当前进度与下一步 |
| `scripts/mem.sh` | 检索封装（`search` / `code` / `root` / `index`） |
| `.memsearch/` | 记忆正文与索引；`memory/*.md` 是唯一事实来源，索引可重建 |

## 谁读哪份

- **日常会话只读 `handoff.md`**；需要改模块/查规范/查命令时再按需读 `ARCHITECTURE.md` / `CONVENTIONS.md` / `README.md`。本文件不在必读清单里。
- **你只需要发话术**，见全局 `START_HERE.md`。命令、禁令、收尾流程都在 `BOOT.md`，此处不重复。