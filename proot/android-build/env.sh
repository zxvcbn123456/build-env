#!/usr/bin/env bash
# Android 构建环境配置（Ubuntu 24.04 aarch64 / PRoot）
# 适配自 Alpine 版：JDK21 + Gradle 9.8.1 + NDK r30 + SDK API 37（platform 已内置）
#
# 用法:  source /opt/android-build/env.sh
#        build.sh / android.sh 会自动 source

# ---- 工具链根目录（与构建环境挂载解压位置一致）----
export ANDROID_HOME=/opt/android-sdk
export ANDROID_SDK_ROOT=$ANDROID_HOME
export ANDROID_NDK_HOME=/opt/android-ndk-r30
export ANDROID_NDK_ROOT=$ANDROID_NDK_HOME

export JAVA_HOME=/opt/temurin21
export GRADLE_HOME=/opt/gradle/gradle-9.8.1
# Gradle 缓存统一放在 $HOME/.gradle（即 /root/.gradle），与 Gradle 默认行为一致。
# 早先这里写的是 /opt/android-build/.gradle，导致"source 过的用 /opt 那份、
# 没 source 直接跑 gradle 的用 /root 那份"，同一批依赖存两遍（各 240M+）。
# 统一到默认位置后，无论是否 source 都命中同一份缓存。
# $HOME 可能为空（某些非交互场景），兜底到 /root
_AB_GRADLE_HOME_BASE="${HOME:-/root}"
export GRADLE_USER_HOME="${GRADLE_USER_HOME:-$_AB_GRADLE_HOME_BASE/.gradle}"
unset _AB_GRADLE_HOME_BASE

# Node.js：优先用 /opt 下的新版（apt 的 nodejs 是 18.x 且被多个包依赖，
# 不能卸；所以新版放 PATH 最前面，npm 等脚本用 env node 可正确取到）
export NODE_HOME=${NODE_HOME:-/opt/node24}

# aarch64 静态工具（如已解包 sdk-tools-static）
export SDK_TOOLS_STATIC=/opt/android-build/sdk-tools-static

# CMake：优先 SDK 自带，回退 NDK
export ANDROID_CMAKE=${ANDROID_CMAKE:-$ANDROID_HOME/cmake}

# 构建 PATH：只添加尚未出现的项，重复 source 不会累积
# 顺序要求：node 最前（npm 脚本靠 `env node` 找解释器），其后 JDK/Gradle，
# 最后 SDK 工具。逆序插入即可得到这个最终顺序。
_AB_add_path() {
  local d="$1"
  [ -d "$d" ] || return 0
  case ":$PATH:" in
    *":$d:"*) ;;
    *) PATH="$d:$PATH" ;;
  esac
}
# 依次前置；因每次前置，最后执行的会排到最前。
# 所以按"想排在后面的先加"的顺序：SDK 工具 -> JDK/Gradle -> node。
_AB_add_path "${SDK_TOOLS_STATIC}/build-tools"
_AB_add_path "${SDK_TOOLS_STATIC}/platform-tools"
_AB_add_path "$ANDROID_HOME/build-tools/37.0.0"
_AB_add_path "$ANDROID_HOME/platform-tools"
_AB_add_path "$ANDROID_HOME/cmdline-tools/bin"
_AB_add_path "$JAVA_HOME/bin"
_AB_add_path "$GRADLE_HOME/bin"
_AB_add_path "$NODE_HOME/bin"
export PATH

# 国内镜像加速 + 编码
# 注意：这里不要再放 -Dorg.gradle.daemon=false。
# GRADLE_OPTS 是启动参数，优先级高于工程 gradle.properties，
# 会强制关掉守护进程，让 daemon=true 失效，并触发
# "single-use Daemon"（每次构建重新 fork JVM，多花 20~30s）。
# 需要临时关闭守护进程请用: android.sh build <dir> --no-daemon
export GRADLE_OPTS="${GRADLE_OPTS:--Dfile.encoding=UTF-8}"
export JAVA_TOOL_OPTIONS="-Dfile.encoding=UTF-8"

# NDK prebuilt 目录修正
#   r30 自带 linux-arm64（原生 aarch64），无需软链 hack。
#   若有人手动放入了 linux-x86_64 目录（二进制实际是 aarch64），补一个软链兜底。
if [ -d "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64" ] \
   && [ ! -d "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-arm64" ]; then
  ln -sfn linux-x86_64 "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-arm64"
fi

# ---- CMake / Ninja 适配（aarch64）----
# 背景：SDK 里若缺少 cmake，AGP 会从 Google 仓库自动下载，
#       而 Google 只提供 x86_64 版 cmake/ninja —— 在 aarch64 上跑不了。
# 方案：用系统 aarch64 的 cmake/ninja 软链替换 SDK 目录里的 x86_64 二进制。
#       扫描所有 cmake 版本目录，换 AGP 版本后自动生效，无需改脚本。
# 依赖：apt-get install -y cmake ninja-build   （或跑 android.sh deps）

_cmd_is_x86() {
  # 判断 ELF 架构；非 ELF（shell 脚本）返回 1
  local f="$1"
  [ -f "$f" ] || return 1
  local m
  m=$(readelf -h "$f" 2>/dev/null | awk '/Machine/{print $NF}')
  [ -n "$m" ] || return 1
  case "$m" in
    *X86*|*x86*|*i386*|*i686*) return 0 ;;
    *) return 1 ;;
  esac
}

_fix_sdk_cmake() {
  local cmake_root="$ANDROID_HOME/cmake"
  [ -d "$cmake_root" ] || return 0

  local sys_cmake sys_ninja
  sys_cmake=$(command -v cmake 2>/dev/null)
  sys_ninja=$(command -v ninja 2>/dev/null)

  # 系统 cmake/ninja 缺失时提示安装
  if [ -z "$sys_cmake" ] || [ -z "$sys_ninja" ]; then
    echo "[env] ⚠️  未找到系统 cmake/ninja，native 构建会失败。" >&2
    echo "[env]    安装命令:  apt-get update && apt-get install -y cmake ninja-build" >&2
    echo "[env]    或运行:     android.sh deps" >&2
    return 0
  fi

  # 扫描所有 cmake/<版本>/bin 目录
  local d tool target
  for d in "$cmake_root"/*/bin; do
    [ -d "$d" ] || continue
    for tool in cmake ninja; do
      target="$d/$tool"
      [ -e "$target" ] || continue
      # 已是软链 → 指向系统工具则跳过
      if [ -L "$target" ]; then continue; fi
      # 只替换 x86_64 二进制；shell 脚本（如 d8/apksigner）不动
      if _cmd_is_x86 "$target"; then
        local sys_tool="$sys_cmake"
        [ "$tool" = "ninja" ] && sys_tool="$sys_ninja"
        ln -sfn "$sys_tool" "$target" 2>/dev/null && \
          echo "[env]    替换 x86_64 $tool → $sys_tool  ($(basename $(dirname "$d")))"
      fi
    done
  done
}

_fix_sdk_cmake

echo "[env] Android build env loaded (JDK21/Gradle9.8.1/NDK r30/SDK API37)"
echo "  ANDROID_HOME = $ANDROID_HOME"
echo "  NDK          = $ANDROID_NDK_HOME"
echo "  JAVA_HOME    = $JAVA_HOME"
echo "  GRADLE_HOME  = $GRADLE_HOME"
echo "  aapt2        = $ANDROID_HOME/build-tools/37.0.0/aapt2"

# ---- 环境自检（可选）----
# 用法: source env.sh && android_env_check
android_env_check() {
  local ok=0 bad=0
  _toolver() {
    case "$1" in
      unzip) unzip -v 2>/dev/null | head -1 | awk "{print \$2}" ;;
      7z)    7z 2>/dev/null | head -2 | tail -1 | cut -c1-30 ;;
      bzip2) bzip2 --version 2>&1 | head -1 | grep -oiE "version [0-9][0-9.]*" | awk "{print \$2}" ;;
      zstd)  zstd --version 2>&1 | head -1 | grep -o "v[0-9][0-9.]*" ;;
      zip)   zip -v 2>/dev/null | sed -n "2p" | grep -oE "[0-9]+.[0-9]+" | head -1 ;;
      *)     "$1" --version 2>/dev/null | head -1 | cut -c1-40 ;;
    esac
  }
  _ck() {
    local name="$1" cmd="$2" ver
    if command -v "$cmd" >/dev/null 2>&1; then
      ver=$("$cmd" --version 2>&1 | head -1 | cut -c1-60)
      printf "  \033[32m✓\033[0m %-12s %s\n" "$name" "${ver:-已安装}"
      ok=$((ok+1))
    else
      printf "  \033[31m✗\033[0m %-12s 缺失\n" "$name"
      bad=$((bad+1))
    fi
  }
  echo "=== 工具链 ==="
  for p in java javac gradle; do command -v $p >/dev/null && ok=$((ok+1)) || { bad=$((bad+1)); echo "  ✗ $p 缺失"; }; done
  printf "  ✓ java        %s\n" "$(java -version 2>&1 | grep -v Picked | head -1)"
  printf "  ✓ gradle      %s\n" "$(gradle --version 2>/dev/null | grep '^Gradle')"
  echo "=== 构建工具 ==="
  _ck cmake cmake
  printf "  %s ninja       %s\n" "$([ -x "$(command -v ninja)" ] && echo ✓ || echo ✗)" "$(ninja --version 2>/dev/null)"
  echo "=== 压缩工具 ==="
  for t in tar gzip bzip2 xz zstd zip unzip 7z; do
    if command -v $t >/dev/null 2>&1; then printf "  ✓ %-12s %s\n" "$t" "$(_toolver $t)"; ok=$((ok+1));
    else printf "  ✗ %-12s 缺失\n" "$t"; bad=$((bad+1)); fi
  done
  echo "=== 网络工具 ==="
  _ck curl curl
  _ck wget wget
  printf "  %s aria2c      %s\n" "$(command -v aria2c >/dev/null && echo ✓ || echo ✗)" "$(aria2c -v 2>/dev/null | head -1 | awk '{print $3}')"
  echo "=== 语言运行时 ==="
  printf "  %s python3     %s\n" "$(command -v python3 >/dev/null && echo ✓ || echo ✗)" "$(python3 -V 2>&1)"
  printf "  %s node        %-10s %s\n" "$(command -v node >/dev/null && echo ✓ || echo ✗)" "$(node -v 2>&1)" "$(dirname "$(command -v node 2>/dev/null)" 2>/dev/null)"
  printf "  %s npm         %-10s %s\n" "$(command -v npm >/dev/null && echo ✓ || echo ✗)" "$(npm -v 2>&1)" "$(npm config get prefix 2>/dev/null)"
  echo "=== Android SDK ==="
  printf "  %s ANDROID_HOME  %s\n" "$([ -d "$ANDROID_HOME" ] && echo ✓ || echo ✗)" "$ANDROID_HOME"
  printf "  %s platforms     %s\n" "$([ -d "$ANDROID_HOME/platforms/android-37" ] && echo ✓ || echo ✗)" "$(ls "$ANDROID_HOME/platforms" 2>/dev/null | tr '\n' ' ')"
  printf "  %s aapt2         %s\n" "$([ -x "$ANDROID_HOME/build-tools/37.0.0/aapt2" ] && echo ✓ || echo ✗)" "$(readelf -h "$ANDROID_HOME/build-tools/37.0.0/aapt2" 2>/dev/null | awk '/Machine/{print $NF}')"
  printf "  %s NDK           %s\n" "$([ -d "$ANDROID_NDK_HOME" ] && echo ✓ || echo ✗)" "$(sed -n 's/^Pkg.Revision *= *//p' "$ANDROID_NDK_HOME/source.properties" 2>/dev/null)"
  echo
  if [ "$bad" -eq 0 ]; then echo "全部就绪 ($ok 项)"; else echo "有 $bad 项缺失，运行: android.sh deps"; fi
}
