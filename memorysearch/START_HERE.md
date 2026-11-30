# 记忆库 · 总入口

> 一个**全局固定**的项目记忆库。你平时打开的工作区就是**项目代码目录**，不用切到这里来。
> 首次接入和新开对话都由你粘贴一句话触发。最后核对：2026-11-27

## 位置（与 `ai-profile` 档案目录规则一致）

```text
Windows（优先 D 盘）   : D:/ai-profile/memorysearch/
Windows（无 D 有 E 盘）: E:/ai-profile/memorysearch/
Windows（只有 C 盘）   : C:/ai-profile/memorysearch/
macOS / Linux     : ~/ai-profile/memorysearch/
```

下面统一用 `<MEM_ROOT>` 代表上述路径。工作区打开项目代码目录，不要打开记忆库目录。

> **防泄露隔离**：`PROJECTS.md` 和 `projects/` 下的具体项目记忆已由仓库 `.gitignore` 忽略，**仅保存在本机，不会提交到 GitHub**。

## 你要粘贴的两句话

### 第一次接入这个项目

在项目目录里新开对话，整段粘贴（把 `<MEM_ROOT>` 换成当前电脑路径，例如 `D:/ai-profile/memorysearch`）：

```text
读 <MEM_ROOT>/BOOT.md
按「首次接入」执行：分析当前工作区，登记到 PROJECTS.md，把 README、ARCHITECTURE、CONVENTIONS、DECISIONS、handoff 写入记忆库。
写完告诉我写了什么、哪些是推测。先不要改项目代码。
```

你只看「推测待确认」。确认之前它不改代码。

### 以后每个新对话

把 `<项目名>` 换成 `PROJECTS.md` 里的名字，任务写在最后：

```text
先读 <MEM_ROOT>/projects/<项目名>/handoff.md
用三句话复述进度和下一步，等我确认后再做：<任务>
```

只读这一份。写入要求在首次接入时写进该项目 `handoff.md` 的开头，日常不用再贴，也不用再打开别的文件。

### 对话做完以后

不用再发第二句。它读 `handoff.md` 时会看到文首的固定要求：改完代码就更新这份文件。记忆日志写进 `<项目名>_1.md`，这份到 100MB 再写 `_2.md`，不再按日期拆文件。纯解释不写。索引等这段收尾再重建。

## 它替你做了哪些事

| 以前 | 现在 |
|---|---|
| 把记忆目录当工作区打开 | 工作区就是项目目录，记忆库全局固定 |
| 敲 `init-memory.sh` 建目录 | AI 自己调 `attach.sh`，你不感知 |
| 自己填三份文档 | AI 分析代码后直接写，只把「推测项」列出来让你确认 |
| 攒到任务结束才更新 | **每解决一个问题就写一条记忆**，不用你提 |
| 忘了让它收尾 | 首次接入把「改完更新本文件」写进该项目 `handoff.md` 开头。日常只读这一份 |

## 目录

```text
memorysearch/
├── BOOT.md              ← AI 执行手册（接入/日常/收尾/写入规则/体积预算）
├── HABITS.md            ← 跨语言通用习惯与代码行数统计（C/C++/Qt 规范见对应 Skill）
├── PROJECTS.md          ← 本机项目注册表（.gitignore 已忽略，不入 Git）
├── START_HERE.md        ← 本文件（给人看的三步用法）
├── projects/<项目名>/   ← 本机项目记忆目录（.gitignore 已忽略，不入 Git）
├── templates/           ← 五份文档 + 提示页的模板（attach.sh 用）
└── scripts/             ← attach.sh（接入） / mem.sh（检索）
```

## 已知限制

| 事项 | 说明 |
|---|---|
| 写记忆靠 handoff 文首，不是硬机制 | 日常只读这一份，文首写着改完要更新。新接入的项目会自动带上这段固定要求，但极少数情况下模型仍可能漏写 |
| 某个新 Agent 没接上 | 粘贴本文件上面的备用话术即可触发 |
| 索引要重建 | 日常读写 `handoff.md` 不需要索引。要搜索 `.memsearch/memory/` 里的旧日志时，收尾再跑 `index` |
| 目录搬家后 | 重跑 `bash scripts/mem.sh index`，索引里存了绝对路径 |

## 想自己动手（可选）

```bash
cd "<MEM_ROOT>"
bash scripts/attach.sh "<项目代码路径>"    # 接入某项目
bash scripts/mem.sh search "上次那个方案"  # 检索跨项目记忆
```

单个项目的检索命令在 `projects/<项目名>/` 下跑。