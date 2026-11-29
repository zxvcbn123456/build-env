#!/usr/bin/env bash
# 在 Ubuntu runner 上装 Android SDK（不依赖 android-actions/setup-android）
#
# 为什么不用 setup-android：它内部会 `sdkmanager --install tools`，
# 新版 cmdline-tools 已经没有 `tools` 包，直接 exit 1（Failed to find package 'tools'）。
# 这里自己下 cmdline-tools + 装指定组件，版本完全可控。
#
# 用法：
#   bash scripts/setup-android-sdk.sh                       # 默认 API 35 全家桶
#   PKGS="platform-tools platforms;android-36 build-tools;36.0.0" bash scripts/setup-android-sdk.sh
#   SDK_ROOT=/opt/android-sdk bash scripts/setup-android-sdk.sh
set -euo pipefail

CMDLINE_VER="${CMDLINE_VER:-11076708}"
SDK_ROOT="${SDK_ROOT:-$HOME/android-sdk}"
# 下载源：dl.google.com 不可达时改国内镜像
SDK_BASE_URL="${SDK_BASE_URL:-https://dl.google.com/android/repository/}"
# 默认组件：AGP 8.7.x 用 API 35 最稳
DEFAULT_PKGS=(
  "platform-tools"
  "platforms;android-35"
  "build-tools;35.0.0"
  "ndk;27.2.12479018"
  "cmake;3.22.1"
)
if [ -n "${PKGS:-}" ]; then
  # shellcheck disable=SC2206
  PACKAGES=(${PKGS})
else
  PACKAGES=("${DEFAULT_PKGS[@]}")
fi

echo "==> SDK_ROOT=$SDK_ROOT"
echo "==> 组件: ${PACKAGES[*]}"

mkdir -p "$SDK_ROOT"

if [ ! -x "$SDK_ROOT/cmdline-tools/latest/bin/sdkmanager" ]; then
  TMP="$(mktemp -d)"
  URL="${SDK_BASE_URL%/}/commandlinetools-linux-${CMDLINE_VER}_latest.zip"
  echo "==> 下载 $URL"
  curl -fsSL --retry 3 --retry-delay 2 -o "$TMP/cmdline.zip" "$URL"
  unzip -q "$TMP/cmdline.zip" -d "$TMP"
  mkdir -p "$SDK_ROOT/cmdline-tools"
  rm -rf "$SDK_ROOT/cmdline-tools/latest"
  mv "$TMP/cmdline-tools" "$SDK_ROOT/cmdline-tools/latest"
  rm -rf "$TMP"
fi

SDKM="$SDK_ROOT/cmdline-tools/latest/bin/sdkmanager"
chmod +x "$SDKM"

echo "==> 接受许可"
yes 2>/dev/null | "$SDKM" --sdk_root="$SDK_ROOT" --licenses >/dev/null 2>&1 || true

echo "==> 安装组件"
# sdkmanager 只把它认识的包名当参数，逐个装便于定位失败项
for p in "${PACKAGES[@]}"; do
  echo "  -> $p"
  "$SDKM" --sdk_root="$SDK_ROOT" --install "$p" >/dev/null || {
    echo "!! 安装失败: $p" >&2
    "$SDKM" --sdk_root="$SDK_ROOT" --install "$p" | tail -20 >&2 || true
    exit 1
  }
done

# 兼容：AGP 有时只认 settings.gradle 的 compileSdk 主版本目录名
if [ -d "$SDK_ROOT/platforms/android-35" ] && [ ! -e "$SDK_ROOT/platforms/android-35.0" ]; then
  ln -sfn android-35 "$SDK_ROOT/platforms/android-35.0" 2>/dev/null || true
fi

echo "==> 结果"
echo "  platforms   : $(ls "$SDK_ROOT/platforms" 2>/dev/null | tr '\n' ' ')"
echo "  build-tools : $(ls "$SDK_ROOT/build-tools" 2>/dev/null | tr '\n' ' ')"
echo "  ndk         : $(ls "$SDK_ROOT/ndk" 2>/dev/null | tr '\n' ' ')"

# 在 GitHub Actions 里导出环境变量
if [ -n "${GITHUB_ENV:-}" ]; then
  {
    echo "ANDROID_HOME=$SDK_ROOT"
    echo "ANDROID_SDK_ROOT=$SDK_ROOT"
    if [ -d "$SDK_ROOT/ndk/27.2.12479018" ]; then
      echo "ANDROID_NDK_HOME=$SDK_ROOT/ndk/27.2.12479018"
      echo "ANDROID_NDK_ROOT=$SDK_ROOT/ndk/27.2.12479018"
    fi
  } >> "$GITHUB_ENV"
fi
if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$SDK_ROOT/platform-tools" >> "$GITHUB_PATH"
  echo "$SDK_ROOT/cmdline-tools/latest/bin" >> "$GITHUB_PATH"
fi

echo "==> SDK 就绪"
