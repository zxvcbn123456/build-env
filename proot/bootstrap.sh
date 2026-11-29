#!/usr/bin/env bash
# =============================================================================
# proot/bootstrap.sh —— 在 PRoot Ubuntu 24.04 aarch64 上一次装完 Android 构建环境
#
#   JDK 21 (Temurin) / Gradle 9.8.1 / Android SDK API 37 + build-tools 37.0.0
#   NDK r30 / Node 24 / cmake + ninja / /opt/android-build 工具脚本
#
# 用法（root 身份，PRoot 里通常已是 root）：
#     bash proot/bootstrap.sh              # 全量安装，已装的部分自动跳过
#     bash proot/bootstrap.sh --check      # 只做环境自检，不装任何东西
#     bash proot/bootstrap.sh --apt-only   # 只修 apt 源 + 装系统依赖
#     FORCE=1 bash proot/bootstrap.sh      # 强制重装已存在组件
#
# 环境变量可覆盖（一般不用动）：
#     JDK_VER GRADLE_VER CMDLINE_TOOLS_VER BUILD_TOOLS_SDK PLATFORM_SDK NDK_PKG NODE_VER
#     DL_MIRROR       下载镜像前缀，留空走官方源
#     SDK_ROOT JDK_ROOT GRADLE_ROOT NDK_ROOT NODE_ROOT AB_HOME
# =============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# 0. 参数与环境
# ---------------------------------------------------------------------------
MODE="install"
for a in "$@"; do
  case "$a" in
    --check)    MODE="check" ;;
    --apt-only) MODE="apt" ;;
    -h|--help)  sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "未知参数: $a"; exit 2 ;;
  esac
done

# ---- 版本常量（改这里即可升级整套环境，需与 android.sh 顶部常量保持一致）----
JDK_VER="${JDK_VER:-21.0.13_9}"          # 下载文件名里的版本（下划线分隔）
JDK_TAG="${JDK_TAG:-jdk-21.0.13%2B9}"     # release tag（+ 需转义成 %2B）
GRADLE_VER="${GRADLE_VER:-9.8.1}"
CMDLINE_TOOLS_VER="${CMDLINE_TOOLS_VER:-16111833}"   # commandlinetools-linux-<ver>_latest.zip
BUILD_TOOLS_SDK="${BUILD_TOOLS_SDK:-37.0.0}"
PLATFORM_SDK="${PLATFORM_SDK:-android-37.0}"          # sdkmanager 包名
PLATFORM_LINK="${PLATFORM_LINK:-android-37}"          # env.sh 硬检查的目录名（软链）
NDK_PKG="${NDK_PKG:-r30}"                             # r30 / r29 / r28c
NODE_VER="${NODE_VER:-24.22.1}"
# Android SDK 仓库基址：默认腾讯镜像（dl.google.com 在部分网络下不可达）。
# sdkmanager 用 SDK_TEST_BASE_URL 指向同一镜像，build-tools / platform 也从这里拉。
SDK_BASE_URL="${SDK_BASE_URL:-https://mirrors.cloud.tencent.com/AndroidSDK/}"

# ---- 安装位置 ----
SDK_ROOT="${SDK_ROOT:-/opt/android-sdk}"
JDK_ROOT="${JDK_ROOT:-/opt/temurin21}"
GRADLE_ROOT="${GRADLE_ROOT:-/opt/gradle/gradle-${GRADLE_VER}}"
NDK_ROOT="${NDK_ROOT:-/opt/android-ndk-${NDK_PKG}}"
NODE_ROOT="${NODE_ROOT:-/opt/node24}"
AB_HOME="${AB_HOME:-/opt/android-build}"
DL_MIRROR="${DL_MIRROR:-}"

# ---- 下载源 ----
URL_JDK="https://github.com/adoptium/temurin21-binaries/releases/download/${JDK_TAG}/OpenJDK21U-jdk_aarch64_linux_hotspot_${JDK_VER}.tar.gz"
URL_GRADLE="https://services.gradle.org/distributions/gradle-${GRADLE_VER}-bin.zip"
URL_NODE="https://nodejs.org/dist/v${NODE_VER}/node-v${NODE_VER}-linux-arm64.tar.xz"
# cmdline-tools：多版本回退，镜像优先
CMDLINE_VERS=("$CMDLINE_TOOLS_VER" 15859902 14742923 13114758)
# NDK：r30 正式版文件名 android-ndk-r30-linux.zip；beta 期带 -beta1。逐个试。
NDK_PKGS=("android-ndk-${NDK_PKG}-linux.zip" "android-ndk-${NDK_PKG}-beta1-linux.zip")

TMP="$(mktemp -d /tmp/ab-bootstrap.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

C_OK=$'\033[32m'; C_NO=$'\033[31m'; C_HD=$'\033[36m'; C_0=$'\033[0m'
step() { echo; echo "${C_HD}>>> $*${C_0}"; }
ok()   { echo "    ${C_OK}✓${C_0} $*"; }
bad()  { echo "    ${C_NO}✗${C_0} $*"; }
note() { echo "      $*"; }

# 带重试的下载：dl <url> <输出文件>
dl() {
  local url="$1" out="$2"
  [ -n "$DL_MIRROR" ] && url="${DL_MIRROR%/}/${url#https://}"
  note "GET $url"
  if command -v aria2c >/dev/null 2>&1; then
    aria2c -x8 -s8 --allow-overwrite=true --auto-file-renaming=false \
           --console-log-level=warn --summary-interval=0 -d "$(dirname "$out")" -o "$(basename "$out")" "$url" \
      && return 0
  fi
  curl -fL --retry 3 --retry-delay 2 --connect-timeout 20 -o "$out" "$url"
}

need_root() { [ "$(id -u)" -eq 0 ] || { bad "需要 root 身份（PRoot 里通常是 root）"; exit 1; }; }

# ---------------------------------------------------------------------------
# 1. 前置检查
# ---------------------------------------------------------------------------
precheck() {
  step "[0/9] 前置检查"
  local arch; arch="$(uname -m)"
  [ "$arch" = "aarch64" ] && ok "架构 aarch64" || { bad "当前架构 $arch，本脚本只针对 aarch64"; exit 1; }

  local id; id="$(. /etc/os-release && echo "$ID $VERSION_ID")"
  case "$id" in
    *ubuntu*24.04*) ok "系统 $id" ;;
    *) note "系统 $id（脚本按 Ubuntu 24.04 编写，其他版本可能需要微调）" ;;
  esac

  if dpkg --print-foreign-architectures 2>/dev/null | grep -qx amd64; then
    note "注意：系统注册了 amd64 外部架构，apt 可能 404。下一步会锁定 arm64 源。"
    note "      不要删 dpkg 数据库里的 amd64 包，只锁源即可。"
  fi
}

# ---------------------------------------------------------------------------
# 2. apt 源 + 系统依赖
# ---------------------------------------------------------------------------
fix_apt() {
  step "[1/9] apt 源（锁定 Arch:arm64）"
  local f=/etc/apt/sources.list.d/ubuntu.sources
  if [ -f "$f" ]; then
    if grep -q '^Architectures:' "$f"; then
      ok "已存在 Architectures 字段，跳过"
    else
      cp "$f" "$f.bak.$(date +%s)"
      # 在每个 Types: 行后插入 Architectures: arm64（deb822 格式续行规则）
      awk '
        /^Types:/ { print; print "Architectures: arm64"; next }
        { print }
      ' "$f" > "$f.new" && mv "$f.new" "$f"
      ok "已写入 Architectures: arm64（备份 $f.bak.*）"
    fi
  else
    cat > "$f" <<'EOF'
Types: deb
URIs: http://mirrors.aliyun.com/ubuntu/
Suites: noble noble-updates noble-backports noble-security
Components: main restricted universe multiverse
Architectures: arm64
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
    ok "已生成 $f（阿里云 arm64）"
  fi

  step "[2/9] 系统依赖"
  apt-get update -qq || { bad "apt-get update 失败，检查网络或源"; exit 1; }
  # 依赖包见下方 apt-get 命令行
  local PKGS_UNUSED="cmake ninja-build build-essential pkg-config binutils \
tar gzip bzip2 xz-utils zstd zip unzip p7zip-full \
curl wget aria2 ca-certificates openssl \
python3 python3-pip python3-venv git \
file less procps readelf binutils-aarch64-linux-gnu"
  # readelf 在 binutils 里；binutils-aarch64-linux-gnu 不存在于本体系统也无妨，忽略错误
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    -o Dpkg::Options::="--force-confold" -o Dpkg::Options::="--force-confdef" \
    cmake ninja-build build-essential pkg-config binutils \
    tar gzip bzip2 xz-utils zstd zip unzip p7zip-full \
    curl wget aria2 ca-certificates openssl \
    python3 python3-pip python3-venv git file less procps 2>&1 | tail -3
  ok "系统依赖就绪"
  printf "    %-10s %s | %-8s %s\n" cmake "$(cmake --version 2>/dev/null | head -1 | awk '{print $3}')" ninja "$(ninja --version 2>/dev/null)"
}

# ---------------------------------------------------------------------------
# 3. JDK 21
# ---------------------------------------------------------------------------
install_jdk() {
  step "[3/9] JDK 21 (Temurin ${JDK_VER})"
  if [ -x "$JDK_ROOT/bin/javac" ] && [ "${FORCE:-0}" != "1" ]; then
    ok "已存在：$("$JDK_ROOT/bin/java" -version 2>&1 | head -1)"
    return 0
  fi
  dl "$URL_JDK" "$TMP/jdk.tar.gz"
  rm -rf "$JDK_ROOT"; mkdir -p "$JDK_ROOT"
  tar -xzf "$TMP/jdk.tar.gz" -C "$JDK_ROOT" --strip-components=1
  ok "安装到 $JDK_ROOT：$("$JDK_ROOT/bin/java" -version 2>&1 | head -1)"
}

# ---------------------------------------------------------------------------
# 4. Gradle
# ---------------------------------------------------------------------------
install_gradle() {
  step "[4/9] Gradle ${GRADLE_VER}"
  if [ -x "$GRADLE_ROOT/bin/gradle" ] && [ "${FORCE:-0}" != "1" ]; then
    ok "已存在：$("$GRADLE_ROOT/bin/gradle" --version 2>/dev/null | grep '^Gradle' | head -1)"
    return 0
  fi
  dl "$URL_GRADLE" "$TMP/gradle.zip"
  mkdir -p "$(dirname "$GRADLE_ROOT")"
  rm -rf "$GRADLE_ROOT"
  unzip -q "$TMP/gradle.zip" -d "$(dirname "$GRADLE_ROOT")"
  chmod +x "$GRADLE_ROOT/bin/gradle"
  ok "安装到 $GRADLE_ROOT：$("$GRADLE_ROOT/bin/gradle" --version 2>/dev/null | grep '^Gradle' | head -1)"
}

# ---------------------------------------------------------------------------
# 5. Android SDK（cmdline-tools / build-tools / platform / platform-tools）
# ---------------------------------------------------------------------------
install_sdk() {
  step "[5/9] Android SDK（build-tools ${BUILD_TOOLS_SDK} / platform ${PLATFORM_SDK}）"
  mkdir -p "$SDK_ROOT"

  # 5.1 cmdline-tools —— 需要标准布局 cmdline-tools/latest/
  if [ ! -x "$SDK_ROOT/cmdline-tools/latest/bin/sdkmanager" ]; then
    local v got=""
    for v in "${CMDLINE_VERS[@]}"; do
      note "尝试 commandlinetools-linux-${v}_latest.zip"
      if dl "${SDK_BASE_URL%/}/commandlinetools-linux-${v}_latest.zip" "$TMP/cmdline.zip"; then got="$v"; break; fi
    done
    [ -n "$got" ] || { bad "cmdline-tools 下载失败，可用 CMDLINE_TOOLS_VER / SDK_BASE_URL 指定"; exit 1; }
    rm -rf "$TMP/cmdline" && mkdir -p "$TMP/cmdline"
    unzip -q "$TMP/cmdline.zip" -d "$TMP/cmdline"
    mkdir -p "$SDK_ROOT/cmdline-tools"
    rm -rf "$SDK_ROOT/cmdline-tools/latest"
    mv "$TMP/cmdline/cmdline-tools" "$SDK_ROOT/cmdline-tools/latest"
    ok "cmdline-tools ${got} → $SDK_ROOT/cmdline-tools/latest"
  else
    ok "cmdline-tools 已存在"
  fi

  local SDKM="$SDK_ROOT/cmdline-tools/latest/bin/sdkmanager"
  chmod +x "$SDKM"
  export JAVA_HOME="$JDK_ROOT"
  export PATH="$JDK_ROOT/bin:$PATH"
  export ANDROID_HOME="$SDK_ROOT" ANDROID_SDK_ROOT="$SDK_ROOT"
  # 让 sdkmanager 也从镜像拉包（它默认写死 dl.google.com）
  export SDK_TEST_BASE_URL="${SDK_BASE_URL%/}/"

  # 5.2 licenses
  yes 2>/dev/null | "$SDKM" --sdk_root="$SDK_ROOT" --licenses >/dev/null 2>&1 || true

  # 5.3 组件
  "$SDKM" --sdk_root="$SDK_ROOT" --install \
      "platform-tools" "build-tools;${BUILD_TOOLS_SDK}" "platforms;${PLATFORM_SDK}" 2>&1 | tail -3
  ok "platform-tools / build-tools;${BUILD_TOOLS_SDK} / platforms;${PLATFORM_SDK}"

  # 5.4 env.sh 硬检查 platforms/android-37（不带 .0），补软链
  if [ -d "$SDK_ROOT/platforms/$PLATFORM_SDK" ] && [ ! -e "$SDK_ROOT/platforms/$PLATFORM_LINK" ]; then
    ln -sfn "$PLATFORM_SDK" "$SDK_ROOT/platforms/$PLATFORM_LINK"
    ok "软链 platforms/$PLATFORM_LINK → $PLATFORM_SDK"
  fi
}

# ---------------------------------------------------------------------------
# 6. NDK
# ---------------------------------------------------------------------------
install_ndk() {
  step "[6/9] NDK ${NDK_PKG}"
  if [ -f "$NDK_ROOT/source.properties" ] && [ "${FORCE:-0}" != "1" ]; then
    ok "已存在：$(sed -n 's/^Pkg.Revision *= *//p' "$NDK_ROOT/source.properties")"
    return 0
  fi
  local f okfile=""
  for f in "${NDK_PKGS[@]}"; do
    note "尝试 $f"
    if dl "${SDK_BASE_URL%/}/$f" "$TMP/ndk.zip"; then okfile="$f"; break; fi
  done
  [ -n "$okfile" ] || { bad "NDK 下载失败，请指定 NDK_PKG（r29/r28c…）或改 SDK_BASE_URL"; exit 1; }
  rm -rf "$TMP/ndk" && mkdir -p "$TMP/ndk"
  unzip -q "$TMP/ndk.zip" -d "$TMP/ndk"
  local d="$TMP/ndk/$(ls "$TMP/ndk" | head -1)"
  rm -rf "$NDK_ROOT"; mv "$d" "$NDK_ROOT"
  ok "安装到 $NDK_ROOT：$(sed -n 's/^Pkg.Revision *= *//p' "$NDK_ROOT/source.properties")"
  # r30 的 prebuilt 是原生 linux-arm64；老版本若是 linux-x86_64，env.sh 会补软链
}

# ---------------------------------------------------------------------------
# 7. Node.js
# ---------------------------------------------------------------------------
install_node() {
  step "[7/9] Node.js ${NODE_VER} → $NODE_ROOT"
  if [ -x "$NODE_ROOT/bin/node" ] && [ "${FORCE:-0}" != "1" ]; then
    ok "已存在：$("$NODE_ROOT/bin/node" -v)"
    return 0
  fi
  dl "$URL_NODE" "$TMP/node.tar.xz"
  rm -rf "$NODE_ROOT"; mkdir -p "$NODE_ROOT"
  tar -xJf "$TMP/node.tar.xz" -C "$NODE_ROOT" --strip-components=1
  ok "安装到 $NODE_ROOT：node $("$NODE_ROOT/bin/node" -v) / npm $("$NODE_ROOT/bin/npm" -v)"
}

# ---------------------------------------------------------------------------
# 8. 安装 android-build 工具脚本 + 环境变量
# ---------------------------------------------------------------------------
install_tools() {
  step "[8/9] android-build 脚本 → $AB_HOME"
  local src="$(cd "$(dirname "$0")" && pwd)/android-build"
  [ -d "$src" ] || { bad "找不到 $src"; exit 1; }
  mkdir -p "$AB_HOME"
  cp -f "$src"/*.sh "$src"/gradle.properties "$src"/README.txt "$AB_HOME"/
  chmod +x "$AB_HOME"/*.sh
  [ -f "$AB_HOME/local.properties" ] || {
    sed -e "s#/opt/android-sdk#$SDK_ROOT#" -e "s#/opt/android-ndk-r30#$NDK_ROOT#" \
        "$src/local.properties.example" > "$AB_HOME/local.properties"
  }
  ok "脚本就位：$(ls "$AB_HOME" | tr '\n' ' ')"

  # /etc/profile.d —— 新登录 shell 自动生效（/etc/profile 原文件不动）
  cat > /etc/profile.d/zz-android-build.sh <<EOF
# Android 构建环境（由 proot/bootstrap.sh 生成）
export JAVA_HOME=$JDK_ROOT
export GRADLE_HOME=$GRADLE_ROOT
export ANDROID_HOME=$SDK_ROOT
export ANDROID_SDK_ROOT=$SDK_ROOT
export ANDROID_NDK_HOME=$NDK_ROOT
export ANDROID_NDK_ROOT=$NDK_ROOT
export NODE_HOME=$NODE_ROOT
case ":\$PATH:" in
  *":\$NODE_HOME/bin:"*) ;;
  *) export PATH="\$NODE_HOME/bin:\$JAVA_HOME/bin:\$GRADLE_HOME/bin:\$ANDROID_HOME/cmdline-tools/latest/bin:\$ANDROID_HOME/platform-tools:\$PATH" ;;
esac
EOF
  chmod 644 /etc/profile.d/zz-android-build.sh
  ok "/etc/profile.d/zz-android-build.sh"

  # 顺手把同样的变量追加进 /etc/profile（PRoot 有些场景不读 profile.d）
  if ! grep -q 'zz-android-build' /etc/profile 2>/dev/null; then
    printf '\n# Android 构建环境\n[ -f /etc/profile.d/zz-android-build.sh ] && . /etc/profile.d/zz-android-build.sh\n' >> /etc/profile
    ok "/etc/profile 追加载入语句"
  fi
}

# ---------------------------------------------------------------------------
# 9. 自检
# ---------------------------------------------------------------------------
run_check() {
  step "[9/9] 环境自检"
  # shellcheck disable=SC1090
  source "$AB_HOME/env.sh" >/dev/null
  if declare -f android_env_check >/dev/null; then
    android_env_check
  else
    bad "env.sh 未提供 android_env_check"
  fi
  echo
  echo "下一步："
  echo "  source $AB_HOME/env.sh"
  echo "  android.sh new   ~/myapp com.myco.myapp MyApp"
  echo "  android.sh build ~/myapp"
}

# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------
case "$MODE" in
  check)
    # shellcheck disable=SC1090
    source "$AB_HOME/env.sh" >/dev/null
    android_env_check
    ;;
  apt)
    need_root; precheck; fix_apt
    ;;
  *)
    need_root
    precheck
    fix_apt
    install_jdk
    install_gradle
    install_sdk
    install_ndk
    install_node
    install_tools
    run_check
    echo
    echo "${C_OK}=== 全部完成 ===${C_0}"
    ;;
esac
