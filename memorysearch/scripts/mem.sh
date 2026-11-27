#!/usr/bin/env bash
# memsearch 检索封装（外挂记忆库版）
#
# 本目录是「记忆目录」，与项目代码目录分离。项目代码位置记在同目录的 PROJECT_ROOT 文件里。
# 运行环境查找顺序：本地 .memsearch/.venv → 全局共享 ~/.memsearch-env
#
# 用法: bash scripts/mem.sh <命令> [参数]

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MEM_DIR="$ROOT/.memsearch/memory"
DB="$ROOT/.memsearch/milvus.db"
PROJ_FILE="$ROOT/PROJECT_ROOT"

# 项目代码根目录（可能不存在，不存在就只用记忆功能）
PROJ=""
if [ -f "$PROJ_FILE" ]; then
  PROJ="$(head -1 "$PROJ_FILE" | tr -d '\r' | sed 's/[[:space:]]*$//')"
fi

# huggingface.co 在国内网络常被拦，走镜像
export HF_ENDPOINT="${HF_ENDPOINT:-https://hf-mirror.com}"

SHARED="${MEMSEARCH_HOME:-$HOME/.memsearch-env}"
MS=""
for cand in \
  "$ROOT/.memsearch/.venv/Scripts/memsearch.exe" \
  "$ROOT/.memsearch/.venv/bin/memsearch" \
  "$SHARED/Scripts/memsearch.exe" \
  "$SHARED/bin/memsearch" \
  "${USERPROFILE:-/nonexistent}/.memsearch-env/Scripts/memsearch.exe"
do
  if [ -n "$cand" ] && [ -f "$cand" ]; then MS="$cand"; break; fi
done

need_ms() {
  if [ -z "$MS" ]; then
    echo "未找到 memsearch。建一个全局共享环境即可（所有项目共用，约 466MB）："
    echo '  python -m venv "$HOME/.memsearch-env"'
    echo '  "$HOME/.memsearch-env/Scripts/python.exe" -m pip install "memsearch[onnx]"'
    exit 1
  fi
}

cmd="${1:-help}"
[ $# -gt 0 ] && shift

case "$cmd" in
  search)
    need_ms
    exec "$MS" search "$@" -p onnx --milvus-uri "$DB" ;;
  expand)
    need_ms
    exec "$MS" expand "$@" --milvus-uri "$DB" ;;
  stats)
    need_ms
    exec "$MS" stats --milvus-uri "$DB" ;;
  index)
    need_ms
    exec "$MS" index "$MEM_DIR" -p onnx --milvus-uri "$DB" "$@" ;;
  compact)
    need_ms
    exec "$MS" compact "$@" --milvus-uri "$DB" ;;
  current)
    # 记忆日志：<项目名>_N.md。N 从 1 起，当前份达到 100MB 才用 N+1。不按日期建文件。
    mkdir -p "$MEM_DIR"
    PROJ_NAME="$(basename "$ROOT")"
    LIMIT=$((100 * 1024 * 1024))
    MAX_N=0
    for f in "$MEM_DIR/${PROJ_NAME}_"[0-9]*.md; do
      [ -f "$f" ] || continue
      base="$(basename "$f" .md)"
      num="${base#"${PROJ_NAME}_"}"
      case "$num" in
        ''|*[!0-9]*) continue ;;
      esac
      if [ "$num" -gt "$MAX_N" ]; then
        MAX_N="$num"
      fi
    done
    if [ "$MAX_N" -eq 0 ]; then
      N=1
    else
      CUR="$MEM_DIR/${PROJ_NAME}_${MAX_N}.md"
      SIZE="$(wc -c < "$CUR" | tr -d '[:space:]')"
      if [ "$SIZE" -ge "$LIMIT" ]; then
        N=$((MAX_N + 1))
      else
        N="$MAX_N"
      fi
    fi
    TARGET="$MEM_DIR/${PROJ_NAME}_${N}.md"
    if command -v cygpath >/dev/null 2>&1; then
      cygpath -m "$TARGET"
    else
      echo "$TARGET"
    fi
    ;;
  grep)
    grep -rn -i --color=never "$@" "$MEM_DIR" ;;
  root)
    if [ -z "$PROJ" ]; then
      echo "(未设置 PROJECT_ROOT，本记忆目录未绑定项目代码)"
    elif [ -d "$PROJ" ]; then
      echo "$PROJ"
    else
      echo "警告：PROJECT_ROOT 指向的目录不存在 → $PROJ"
      exit 1
    fi ;;
  code)
    # 在项目代码里做关键词搜索（定位层用，比整目录读便宜得多）
    if [ -z "$PROJ" ] || [ ! -d "$PROJ" ]; then
      echo "PROJECT_ROOT 未设置或目录不存在，无法搜索代码。"
      exit 1
    fi
    shift_args=("$@")
    ( cd "$PROJ" && grep -rn -i --color=never \
        --exclude-dir=.git --exclude-dir=build --exclude-dir=debug --exclude-dir=release \
        --exclude-dir=node_modules --exclude-dir=.memsearch \
        "${shift_args[@]}" . ) ;;
  env)
    echo "memsearch: ${MS:-（未找到）}"
    [ -n "$MS" ] && "$MS" --version
    echo "记忆目录: $ROOT"
    echo "项目代码: ${PROJ:-（未绑定）}" ;;
  *)
    cat <<'EOF'
用法: bash scripts/mem.sh <命令> [参数]

  search "查询词"        语义检索历史记忆（BM25 + 向量混合检索）
  expand <chunk_hash>    展开某条结果的完整章节
  stats                  查看索引统计
  index                  重新索引 .memsearch/memory/
  current                打印该追加的记忆文件（<项目名>_N.md，满 100MB 再 +1）
  grep "关键词"          在记忆里做纯文本搜索（兜底，不需要索引）
  code "关键词"          在项目代码里搜关键词（定位文件用）
  root                   显示绑定的项目代码路径
  env                    查看运行环境与绑定关系

示例:
  bash scripts/mem.sh search "上次那个方案怎么定的" --top-k 5
  bash scripts/mem.sh code "onSendClicked"
EOF
    exit 1 ;;
esac
