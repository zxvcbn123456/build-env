#!/usr/bin/env bash
# =============================================================================
# new-project.sh —— android.sh new 的兼容包装
#
#   new-project.sh <目录> [包名] [应用名]     生成已适配的 Android 工程
#   new-project.sh --help                    显示此帮助
#
# 示例：
#   new-project.sh ~/myapp com.myco.myapp MyApp
#   new-project.sh /opt/myapp                 包名默认 com.example.app
#
# 生成的工程自带全部 aarch64 适配项和提速配置（gradle.properties 取自模板），
# 建好即可:  build.sh <目录>
#
# 参数校验在此做，错误提示比直接调 android.sh 更明确。
# =============================================================================
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ANDROID_SH="$DIR/android.sh"

if [ ! -x "$ANDROID_SH" ]; then
  echo "错误: 找不到可执行的 $ANDROID_SH" >&2
  echo "      构建环境可能未正确解压到 /opt/android-build" >&2
  exit 2
fi

case "${1:-}" in
  -h|--help|help)
    sed -n '3,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 0
    ;;
  "")
    echo "错误: 缺少工程目录参数" >&2
    echo >&2
    echo "用法: new-project.sh <目录> [包名] [应用名]" >&2
    echo "示例: new-project.sh ~/myapp com.myco.myapp MyApp" >&2
    exit 2
    ;;
esac

DEST="$1"
PKG="${2:-com.example.app}"
APPNAME="${3:-App}"

# ---- 参数校验（提前失败，信息更清楚）----
# 包名：至少两段，每段字母开头，只含字母数字下划线
if ! printf '%s' "$PKG" | grep -qE '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$'; then
  echo "错误: 包名格式非法: $PKG" >&2
  echo "      要求至少两段、每段字母开头、只含字母数字下划线" >&2
  echo "      例: com.myco.myapp" >&2
  exit 2
fi

# 包名不能含 Java 关键字（AGP 会拒绝，且要到 evaluation 阶段才报错）
_HIT=""
_JAVA_KW="abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for goto if implements import instanceof int interface long native new package private protected public return short static strictfp super switch synchronized this throw throws transient try void volatile while true false null"
for _seg in $(printf '%s' "$PKG" | tr '.' ' '); do
  for _kw in $_JAVA_KW; do
    if [ "$_seg" = "$_kw" ]; then _HIT="$_seg"; break 2; fi
  done
done
if [ -n "$_HIT" ]; then
  echo "错误: 包名 '$PKG' 含 Java 关键字 '$_HIT'，AGP 不接受" >&2
  echo "      请换个词，如 com.myco.my${_HIT}app" >&2
  exit 2
fi

# 包名不能是 Android 已占用/示例前缀
case "$PKG" in
  com.example.app|com.android.*)
    echo "警告: 包名 $PKG 属于示例/系统保留前缀，发布前请改名" >&2
    ;;
esac

# 应用名不能为空或含换行（会破坏 AndroidManifest.xml）
if [ -z "$APPNAME" ] || printf '%s' "$APPNAME" | grep -q '[[:cntrl:]]'; then
  echo "错误: 应用名非法（不能为空或含控制字符）" >&2
  exit 2
fi

# 目标目录若已存在且非空，android.sh 会拒绝，这里提前说清楚
EXPANDED="${DEST/#\~/$HOME}"
if [ -e "$EXPANDED" ] && [ -n "$(ls -A "$EXPANDED" 2>/dev/null)" ]; then
  echo "错误: 目标目录已存在且非空: $EXPANDED" >&2
  echo "      请换一个目录，或先删除该目录" >&2
  exit 3
fi

exec "$ANDROID_SH" new "$DEST" "$PKG" "$APPNAME"
