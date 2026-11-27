#!/usr/bin/env bash
# 把当前（或指定）项目接入全局记忆库。
#
# 用法（AI 调用，不需要用户手敲）：
#   bash scripts/attach.sh                       # 接入当前工作目录对应的项目
#   bash scripts/attach.sh <项目代码路径> # 接入指定项目
#   bash scripts/attach.sh E:/code/x 自定义名字
#
# 行为：
#   - 在 <记忆库>/projects/<项目名>/ 建记忆目录（已存在则复用）
#   - 写入 PROJECT_ROOT、复制六份模板、建 .memsearch、建索引
#   - 更新 PROJECTS.md 注册表
#   - **完全不碰项目目录**

set -uo pipefail

MEM_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MEM_ROOT_W="$(cd "$MEM_ROOT" && { pwd -W 2>/dev/null || pwd; })"

PROJ="${1:-}"
if [ -z "$PROJ" ]; then
  PROJ="$(pwd -W 2>/dev/null || pwd)"
fi
NAME="${2:-}"

if [ ! -d "$PROJ" ]; then
  echo "错误：项目目录不存在 → $PROJ"
  exit 1
fi

PROJ="$(cd "$PROJ" && { pwd -W 2>/dev/null || pwd; })"

# ---------- 决定记忆目录名（重名时加路径指纹）----------
[ -z "$NAME" ] && NAME="$(basename "$PROJ")"
DST="$MEM_ROOT/projects/$NAME"

if [ -e "$DST" ]; then
  EXISTING="$(head -1 "$DST/PROJECT_ROOT" 2>/dev/null | tr -d '\r' | sed 's/[[:space:]]*$//')"
  if [ -n "$EXISTING" ] && [ "$EXISTING" != "$PROJ" ]; then
    FINGERPRINT="$(printf '%s' "$PROJ" | md5sum | cut -c1-6)"
    NAME="$NAME-$FINGERPRINT"
    DST="$MEM_ROOT/projects/$NAME"
    echo "同名项目已存在，改用带指纹的目录名：$NAME"
  fi
fi

REUSED=0
[ -d "$DST" ] && REUSED=1

echo "项目代码 : $PROJ"
echo "记忆目录 : $DST"
echo ""

# ---------- 1. 目录与文档 ----------
mkdir -p "$DST"
printf '%s\n' "$PROJ" > "$DST/PROJECT_ROOT"

for f in START_HERE.md README.md ARCHITECTURE.md DECISIONS.md CONVENTIONS.md handoff.md; do
  if [ -f "$DST/$f" ]; then
    continue
  fi
  if [ -f "$MEM_ROOT/templates/$f" ]; then
    cp "$MEM_ROOT/templates/$f" "$DST/$f"
    echo "  新建 $f"
  fi
done

mkdir -p "$DST/scripts"
cp "$MEM_ROOT/scripts/mem.sh" "$DST/scripts/mem.sh"

# ---------- 2. 语义记忆 ----------
mkdir -p "$DST/.memsearch/memory"
: > "$DST/.memsearch/memory/.keep"

if [ ! -f "$DST/.memsearch/PROJECT.md" ]; then
  cat > "$DST/.memsearch/PROJECT.md" <<'EOF'
# PROJECT.md

> 语义记忆：项目层面的长期状态。比日志更稳定、更浓缩。
> 最后核对：待填

## 项目定位

待填。

## 当前阶段

待填。

## 里程碑

| 时间 | 里程碑 | 状态 |
|---|---|---|
|  |  |  |

## 主要风险

| 风险 | 影响 | 应对 |
|---|---|---|
|  |  |  |

## 长期约定

- 记忆以 Markdown 为唯一事实来源，向量索引只是可重建的缓存
- 记忆目录在项目之外，项目仓库零改动
EOF
  echo "  新建 .memsearch/PROJECT.md"
fi

if [ ! -f "$DST/.memsearch/USER.md" ]; then
  cat > "$DST/.memsearch/USER.md" <<'EOF'
# USER.md

> 语义记忆：关于使用者的稳定信息。让新窗口不用重新认识你。
> 最后核对：待填

## 基本信息

- 称呼：
- 角色：

## 技术背景

待填。

## 工作习惯与偏好

- 待填

## 沟通偏好

- 结论先行，再给依据
- 不要用"很好的问题"这类客套开头
EOF
  echo "  新建 .memsearch/USER.md"
fi

# ---------- 3. 注册表 ----------
REG="$MEM_ROOT/PROJECTS.md"
DATE="$(date +%Y-%m-%d)"

if [ ! -f "$REG" ]; then
  cat > "$REG" <<'EOF'
# 项目注册表

> AI 靠这张表按代码路径找到对应记忆目录。由 `scripts/attach.sh` 自动维护，不要手改格式。

| 项目名 | 代码路径 | 记忆目录 | 接入日期 |
|---|---|---|---|
EOF
fi

TMP="$(mktemp)"
grep -v -F "| $PROJ |" "$REG" > "$TMP" 2>/dev/null
mv "$TMP" "$REG"
printf '| %s | %s | projects/%s | %s |\n' "$NAME" "$PROJ" "$NAME" "$DATE" >> "$REG"
echo "  更新 PROJECTS.md 注册表"

# ---------- 4. 索引 ----------
bash "$DST/scripts/mem.sh" index 2>&1 | tail -2

echo ""
if [ "$REUSED" = "1" ]; then
  echo "结果：复用已有记忆目录（MEM_DIR=$DST）"
else
  echo "结果：新建记忆目录（MEM_DIR=$DST）"
fi
echo "项目目录未做任何改动。"
