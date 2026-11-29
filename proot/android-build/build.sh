#!/usr/bin/env bash
# =============================================================================
# build.sh —— android.sh build 的兼容包装（老习惯可用，新脚本请直接用 android.sh）
#
#   build.sh                          构建 demo（=PROJECT_DIR 或 $DIR/demo），默认 assembleDebug
#   build.sh <task>                   指定 gradle task，如 assembleRelease
#   build.sh <目录> [task]            构建指定工程
#   build.sh --no-daemon              透传给 android.sh（内存紧张时用）
#   build.sh --workers=4              透传并行度
#   build.sh --refresh-deps           强制刷新依赖
#   build.sh --clean                  清理工程（等价 android.sh clean）
#   build.sh --new <目录> [包名] [应用名]  新建工程（等价 android.sh new）
#   build.sh --help                   显示此帮助
#
# 环境变量：
#   PROJECT_DIR=<目录>   不传目录参数时的默认工程（优先于 $DIR/demo）
#
# 说明：参数原样透传给 android.sh，这里不做二次解析，
#       避免把 --no-daemon 之类误当成 gradle task。
# =============================================================================
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ANDROID_SH="$DIR/android.sh"

if [ ! -x "$ANDROID_SH" ]; then
  echo "错误: 找不到可执行的 $ANDROID_SH" >&2
  echo "      构建环境可能未正确解压到 /opt/android-build" >&2
  exit 2
fi

# ---- 无参数：构建默认工程 ----
if [ $# -eq 0 ]; then
  DEFAULT_PROJ="${PROJECT_DIR:-$DIR/demo}"
  if [ ! -d "$DEFAULT_PROJ" ]; then
    echo "错误: 默认工程目录不存在: $DEFAULT_PROJ" >&2
    echo "      请先生成工程:  build.sh --new <目录> <包名> <应用名>" >&2
    echo "      或指定目录:    build.sh <目录>" >&2
    echo "      或用环境变量:  PROJECT_DIR=<目录> build.sh" >&2
    exit 2
  fi
  exec "$ANDROID_SH" build "$DEFAULT_PROJ" assembleDebug
fi

# ---- 首个参数分发 ----
case "$1" in
  -h|--help|help)
    sed -n '3,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 0
    ;;
  --clean|-c)
    shift
    if [ $# -eq 0 ]; then
      DEFAULT_PROJ="${PROJECT_DIR:-$DIR/demo}"
      exec "$ANDROID_SH" clean "$DEFAULT_PROJ"
    fi
    exec "$ANDROID_SH" clean "$@"
    ;;
  --new|-n)
    shift
    if [ $# -eq 0 ]; then
      echo "错误: --new 需要工程目录参数" >&2
      echo "用法: build.sh --new <目录> [包名] [应用名]" >&2
      exit 2
    fi
    exec "$ANDROID_SH" new "$@"
    ;;
  # 以 - 开头的一律是 gradle/android.sh 选项，原样透传，
  # 工程目录取 PROJECT_DIR 或 demo
  -*)
    DEFAULT_PROJ="${PROJECT_DIR:-$DIR/demo}"
    exec "$ANDROID_SH" build "$DEFAULT_PROJ" "$@"
    ;;
  # 看起来像目录（已存在且含 settings.gradle，或以 / ~ . 开头）
  *)
    if [ -d "$1" ] && { [ -f "$1/settings.gradle" ] || [ -f "$1/settings.gradle.kts" ]; }; then
      exec "$ANDROID_SH" build "$@"
    fi
    # 否则视为 gradle task，构建默认工程
    DEFAULT_PROJ="${PROJECT_DIR:-$DIR/demo}"
    exec "$ANDROID_SH" build "$DEFAULT_PROJ" "$@"
    ;;
esac
