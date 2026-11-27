#!/usr/bin/env bash
# 兼容壳：旧命令名仍可用，实际调用 attach.sh
#
# 用法：bash scripts/init-memory.sh [项目路径] [记忆目录名]
#      省略项目路径时，使用当前工作目录。

MEM_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec bash "$MEM_ROOT/scripts/attach.sh" "$@"
