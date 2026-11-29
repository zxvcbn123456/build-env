#!/usr/bin/env bash
# =============================================================================
# Android 一体化工具（Ubuntu 24.04 aarch64 / PRoot）
# 适配: JDK 21 / Gradle 9.8.1 / AGP 9.4.0 / Kotlin 2.1.20 / NDK r30 / API 37
#
#   android.sh new   <目录> [包名] [应用名]      生成已适配的 Android 工程
#   android.sh build [目录] [gradle task]        构建工程（默认 ./demo）
#   android.sh clean [目录]                      清理工程
#   android.sh env                               打印环境信息
#   android.sh deps [--upgrade] [--no-cache]     安装全套依赖 + 还原 Gradle 缓存
#   android.sh check                             环境自检
#   android.sh node [版本]                       安装/更新 Node.js（默认最新 LTS）
#   android.sh cache export/import/info           Gradle 缓存打包 / 还原 / 查看
#
# 示例:
#   android.sh new  ~/myapp com.myco.myapp MyApp
#   android.sh build ~/myapp
#   android.sh build ~/myapp assembleRelease
#   android.sh clean ~/myapp
#
# 生成/构建的工程已内置全部 aarch64 适配项，无需额外配置。
# =============================================================================
set -euo pipefail

ENV_SH=/opt/android-build/env.sh
[ -f "$ENV_SH" ] || { echo "错误: 找不到 $ENV_SH（构建环境未安装）"; exit 2; }
source "$ENV_SH" >/dev/null

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"

# ---- 版本常量（与 /opt 构建环境匹配，勿随意改动）----
AGP_VERSION="9.4.0"
KOTLIN_VERSION="2.4.21"
COMPOSE_BOM="2026.09.00"
COMPOSE_ACTIVITY="1.13.0"
CORE_KTX="1.19.1"
COMPILE_SDK="37"
MIN_SDK="24"
TARGET_SDK="37"
# NDK r30: 版本号从 source.properties 动态读取（不同包版本号不同，写死会 CXX1104）
NDK_VERSION="$(sed -n "s/^Pkg.Revision *= *//p" "$ANDROID_NDK_HOME/source.properties" 2>/dev/null | tr -d "[:space:]")"
[ -n "$NDK_VERSION" ] || NDK_VERSION="30.0.16248370"
BUILD_TOOLS_VERSION="37.0.0"
CMAKE_VERSION="3.22.1"
AAPT2_OVERRIDE="$ANDROID_HOME/build-tools/37.0.0/aapt2"
# r30 prebuilt 是原生 linux-arm64
NDK_PREBUILT="linux-arm64"

# =============================================================================
# 子命令: new —— 生成工程
# =============================================================================
cmd_new() {
  local DEST="${1:-}" PKG="${2:-com.example.app}" APPNAME="${3:-App}"
  if [ -z "$DEST" ]; then
    echo "用法: $0 new <工程目录> [包名] [应用名]"
    exit 2
  fi

  [ -x "$AAPT2_OVERRIDE" ] || { echo "错误: aapt2 不存在: $AAPT2_OVERRIDE"; exit 2; }
  [ -d "$ANDROID_NDK_HOME" ] || { echo "错误: NDK 不存在: $ANDROID_NDK_HOME"; exit 2; }

  # ---- 包名校验 ----
  # 1) 基本格式：至少两段，每段字母开头，只含字母数字下划线
  if ! printf '%s' "$PKG" | grep -qE '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$'; then
    echo "错误: 包名格式非法: $PKG" >&2
    echo "      要求至少两段、每段字母开头、只含字母数字下划线" >&2
    echo "      例: com.myco.myapp" >&2
    exit 2
  fi
  # 2) 不能含 Java 关键字（AGP 会报 "not a valid Java package name as
  #    'xxx' is a Java keyword"，且报错点在建 build.gradle 时才出现，很晚）
  local _seg _kw _hit=""
  local _JAVA_KW="abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for goto if implements import instanceof int interface long native new package private protected public return short static strictfp super switch synchronized this throw throws transient try void volatile while true false null"
  for _seg in $(printf '%s' "$PKG" | tr '.' ' '); do
    for _kw in $_JAVA_KW; do
      if [ "$_seg" = "$_kw" ]; then _hit="$_seg"; break 2; fi
    done
  done
  if [ -n "$_hit" ]; then
    echo "错误: 包名 '$PKG' 含 Java 关键字 '$_hit'，AGP 不接受" >&2
    echo "      请换个词，如 com.myco.my${_hit}app" >&2
    exit 2
  fi

  DEST="${DEST/#\~/$HOME}"
  local APP_DIR="$DEST/app"
  local SRC_DIR="$APP_DIR/src/main"
  local PKG_PATH PROJECT_NAME CLASS_NAME
  PKG_PATH=$(echo "$PKG" | tr '.' '/')
  PROJECT_NAME=$(basename "$DEST")
  CLASS_NAME=$(echo "$APPNAME" | sed 's/[^A-Za-z0-9]//g')
  [ -n "$CLASS_NAME" ] || CLASS_NAME="App"

  if [ -e "$DEST" ] && [ -n "$(ls -A "$DEST" 2>/dev/null)" ]; then
    echo "错误: 目标目录已存在且非空: $DEST"; exit 3
  fi

  echo ">>> 生成工程: $DEST"
  echo "    包名=$PKG  应用名=$APPNAME  主类=${CLASS_NAME}Activity"
  echo "    AGP=$AGP_VERSION  Kotlin=$KOTLIN_VERSION  Compose BOM=$COMPOSE_BOM"
  echo "    compileSdk=$COMPILE_SDK  NDK=r30  JDK=21  Gradle=9.8.1"

  mkdir -p "$APP_DIR/src/main/java/$PKG_PATH"
  mkdir -p "$SRC_DIR/res/values" "$SRC_DIR/cpp" "$SRC_DIR/jniLibs/arm64-v8a"

  # ---- settings.gradle ----
  cat > "$DEST/settings.gradle" <<EOF
pluginManagement {
    repositories {
        maven { url 'https://maven.aliyun.com/repository/google' }
        maven { url 'https://maven.aliyun.com/repository/gradle-plugin' }
        maven { url 'https://maven.aliyun.com/repository/public' }
        google()
        mavenCentral()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.PREFER_SETTINGS)
    repositories {
        maven { url 'https://maven.aliyun.com/repository/google' }
        maven { url 'https://maven.aliyun.com/repository/central' }
        maven { url 'https://maven.aliyun.com/repository/public' }
        google()
        mavenCentral()
    }
}
rootProject.name = "$PROJECT_NAME"
include ':app'
EOF

  # ---- 根 build.gradle ----
  cat > "$DEST/build.gradle" <<EOF
plugins {
    id 'com.android.application' version '$AGP_VERSION' apply false
    id 'org.jetbrains.kotlin.plugin.compose' version '$KOTLIN_VERSION' apply false
}
EOF

  # ---- gradle.properties（从模板读取，含全部 aarch64/提速项）----
  # 模板在 $SELF_DIR/gradle.properties；读取后替换 aapt2 路径占位
  local GP_TEMPLATE="$SELF_DIR/gradle.properties"
  if [ -f "$GP_TEMPLATE" ]; then
    sed "s|^android.aapt2FromMavenOverride=.*|android.aapt2FromMavenOverride=$AAPT2_OVERRIDE|" \
      "$GP_TEMPLATE" > "$DEST/gradle.properties"
  else
    # 模板缺失时的兜底配置（与 gradle.properties 模板保持一致）
    cat > "$DEST/gradle.properties" <<GPEOF
org.gradle.jvmargs=-Xmx1280m -XX:MaxMetaspaceSize=512m -XX:+UseG1GC -XX:MaxGCPauseMillis=200 -Dfile.encoding=UTF-8
org.gradle.daemon=true
org.gradle.parallel=true
org.gradle.caching=true
org.gradle.configuration-cache=true
org.gradle.configuration-cache.problems=warn
android.useAndroidX=true
android.nonTransitiveRClass=true
android.aapt2FromMavenOverride=$AAPT2_OVERRIDE
android.suppressUnsupportedCompileSdk=$COMPILE_SDK
android.sync.suppressAgpWarnings=UNSUPPORTED_PROJECT_OPTION_USE,EXTERNAL_NATIVE_BUILD_CONFIGURATION
GPEOF
  fi

  # ---- local.properties ----
  cat > "$DEST/local.properties" <<EOF
sdk.dir=$ANDROID_HOME
ndk.dir=$ANDROID_NDK_HOME
EOF

  # ---- app/build.gradle ----
  local NDK_LINE=""
  [ -n "$NDK_VERSION" ] && NDK_LINE="    ndkVersion '$NDK_VERSION'"
  cat > "$APP_DIR/build.gradle" <<EOF
plugins {
    id 'com.android.application'
    id 'org.jetbrains.kotlin.plugin.compose'
}

android {
    namespace '$PKG'
    compileSdk $COMPILE_SDK
    buildToolsVersion '$BUILD_TOOLS_VERSION'
$NDK_LINE

    defaultConfig {
        applicationId "$PKG"
        minSdk $MIN_SDK
        targetSdk $TARGET_SDK
        versionCode 1
        versionName "1.0"

        ndk { abiFilters 'arm64-v8a' }
        externalNativeBuild {
            cmake {
                cppFlags "-std=c++17"
                arguments "-DANDROID_STL=c++_static"
            }
        }
    }

    buildTypes {
        release {
            minifyEnabled false
            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'
        }
    }

    externalNativeBuild {
        cmake {
            path "src/main/cpp/CMakeLists.txt"
        }
    }

    compileOptions {
        sourceCompatibility JavaVersion.VERSION_21
        targetCompatibility JavaVersion.VERSION_21
    }
    buildFeatures { compose true }
}

dependencies {
    implementation 'androidx.core:core-ktx:$CORE_KTX'
    implementation 'androidx.activity:activity-compose:$COMPOSE_ACTIVITY'

    def composeBom = platform('androidx.compose:compose-bom:$COMPOSE_BOM')
    implementation composeBom
    implementation 'androidx.compose.ui:ui'
    implementation 'androidx.compose.ui:ui-graphics'
    implementation 'androidx.compose.ui:ui-tooling-preview'
    implementation 'androidx.compose.material3:material3'
    debugImplementation 'androidx.compose.ui:ui-tooling'
}
EOF

  cat > "$APP_DIR/proguard-rules.pro" <<'EOF'
# 默认规则。如需保留 JNI 方法（被 native 层反射调用）可加：
# -keepclasseswithmembernames class * { native <methods>; }
EOF

  # ---- AndroidManifest.xml ----
  cat > "$SRC_DIR/AndroidManifest.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application
        android:label="$APPNAME"
        android:theme="@android:style/Theme.Material.Light.NoActionBar">
        <activity
            android:name=".${CLASS_NAME}Activity"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
EOF

  # ---- 主 Activity（Compose + JNI）----
  cat > "$APP_DIR/src/main/java/$PKG_PATH/${CLASS_NAME}Activity.kt" <<EOF
package $PKG

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp

class ${CLASS_NAME}Activity : ComponentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            MaterialTheme {
                Surface(modifier = Modifier.fillMaxSize()) {
                    Greeting(nativeHello())
                }
            }
        }
    }

    /** 对应 cpp/native-lib.cpp 中的 Java_${PKG//./_}_${CLASS_NAME}Activity_nativeHello */
    private external fun nativeHello(): String

    companion object {
        init { System.loadLibrary("native-lib") }
    }
}

@Composable
fun Greeting(message: String, modifier: Modifier = Modifier) {
    Column(
        modifier = modifier.fillMaxSize().padding(24.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Text(text = message, style = MaterialTheme.typography.headlineSmall)
        Text(text = "Kotlin $KOTLIN_VERSION + Compose $COMPOSE_BOM", style = MaterialTheme.typography.bodyMedium)
    }
}
EOF

  # ---- JNI + CMake ----
  local JNI_FN="Java_$(echo "$PKG" | tr '.' '_')_${CLASS_NAME}Activity_nativeHello"
  cat > "$SRC_DIR/cpp/native-lib.cpp" <<EOF
#include <jni.h>
#include <string>

extern "C" JNIEXPORT jstring JNICALL
${JNI_FN}(JNIEnv *env, jobject /* this */) {
    return env->NewStringUTF("Hello from NDK r30 / clang 21 (arm64)");
}
EOF

  cat > "$SRC_DIR/cpp/CMakeLists.txt" <<'EOF'
cmake_minimum_required(VERSION 3.22)
project("native-lib")

add_library(native-lib SHARED native-lib.cpp)

find_library(log-lib log)
target_link_libraries(native-lib ${log-lib})
EOF

  # ---- .gitignore ----
  cat > "$DEST/.gitignore" <<'EOF'
*.iml
.gradle/
/local.properties
/.idea/
.DS_Store
/build
/app/build
/app/.cxx
/captures
.externalNativeBuild
.cxx
EOF

  echo
  echo ">>> 完成。工程结构:"
  find "$DEST" -type f | sed "s|$DEST|.|" | sort
  echo
  echo ">>> 构建:  $0 build $DEST"
}

# =============================================================================
# 子命令: build —— 构建工程
# =============================================================================
cmd_build() {
  local PROJECT_DIR="" TASK="" EXTRA_ARGS=() NO_DAEMON=0
  # 解析参数：目录、task、以及 --no-daemon / --workers=N / 其他 gradle 选项
  while [ $# -gt 0 ]; do
    case "$1" in
      --no-daemon)     NO_DAEMON=1; shift ;;
      --workers=*)     EXTRA_ARGS+=("$1"); shift ;;
      --refresh-deps)  EXTRA_ARGS+=("--refresh-dependencies"); shift ;;
      -*)              EXTRA_ARGS+=("$1"); shift ;;
      *)
        if [ -z "$PROJECT_DIR" ]; then PROJECT_DIR="$1"
        elif [ -z "$TASK" ]; then TASK="$1"
        else EXTRA_ARGS+=("$1"); fi
        shift ;;
    esac
  done
  PROJECT_DIR="${PROJECT_DIR:-$SELF_DIR/demo}"
  TASK="${TASK:-assembleDebug}"
  PROJECT_DIR="${PROJECT_DIR/#\~/$HOME}"

  # 官方推荐的 aapt2 路径可由 env 覆盖，便于多 SDK 共存
  local AAPT2_PATH="${AAPT2_OVERRIDE:-$ANDROID_HOME/build-tools/37.0.0/aapt2}"

  if [ ! -f "$PROJECT_DIR/settings.gradle" ] && [ ! -f "$PROJECT_DIR/settings.gradle.kts" ]; then
    echo "错误: $PROJECT_DIR 不是 Gradle 工程（缺 settings.gradle）。"
    exit 2
  fi

  echo "=========================================="
  echo " 项目目录 : $PROJECT_DIR"
  echo " Gradle   : $TASK"
  echo " JAVA     : $(java -version 2>&1 | grep -v '^Picked' | head -1)"
  if [ "$NO_DAEMON" -eq 1 ]; then echo " 守护进程 : 关闭（--no-daemon）"; else echo " 守护进程 : 开启"; fi
  echo "=========================================="

  # 自动补全 local.properties（多 SDK 环境可预先写好）
  if [ ! -f "$PROJECT_DIR/local.properties" ]; then
    cat > "$PROJECT_DIR/local.properties" <<EOF2
sdk.dir=$ANDROID_HOME
ndk.dir=$ANDROID_NDK_HOME
EOF2
    echo "[build] 已生成 local.properties"
  fi

  # 确保 aapt2 覆盖项存在（老工程可能没有这一行）
  if [ -f "$PROJECT_DIR/gradle.properties" ] && \
     ! grep -q '^android\.aapt2FromMavenOverride=' "$PROJECT_DIR/gradle.properties"; then
    printf '\n# 自动补全（aarch64 必需）\nandroid.aapt2FromMavenOverride=%s\n' "$AAPT2_PATH" \
      >> "$PROJECT_DIR/gradle.properties"
    echo "[build] 已补全 gradle.properties 的 aapt2 覆盖项"
  fi


  cd "$PROJECT_DIR"
  local STAMP LOG RC START ELAPSED
  local GRADLE_OPTS_ARR=()
  STAMP=$(date +%s); LOG="/tmp/build-$STAMP.log"

  # 守护进程开关
  if [ "$NO_DAEMON" -eq 1 ]; then
    GRADLE_OPTS_ARR+=(--no-daemon)
  fi

  START=$(date +%s)
  set +e
  gradle "${GRADLE_OPTS_ARR[@]}" --console=plain "$TASK" "${EXTRA_ARGS[@]}" 2>&1 | tee "$LOG"
  RC=${PIPESTATUS[0]}
  set -e
  ELAPSED=$(( $(date +%s) - START ))

  echo "=========================================="
  if [ "$RC" -eq 0 ]; then
    printf " 构建成功（耗时 %ds）\n" "$ELAPSED"
    echo " 产物:"
    local found=0
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      found=1
      printf "   %s (%s)\n" "$f" "$(du -h "$f" | cut -f1)"
    done < <(find "$PROJECT_DIR" -path "*/build/outputs/*" \( -name "*.apk" -o -name "*.aar" \) 2>/dev/null)
    [ "$found" -eq 1 ] || echo "   (无 apk/aar 产物，任务可能不是打包类)"
    # 产物合理性校验：太小说明可能没真写盘
    local apk
    apk=$(find "$PROJECT_DIR" -path "*/build/outputs/apk/*" -name "*.apk" 2>/dev/null | head -1)
    if [ -n "$apk" ]; then
      local sz
      sz=$(stat -c%s "$apk" 2>/dev/null || echo 0)
      if [ "$sz" -lt 1048576 ]; then
        echo "   ⚠️  警告: APK 仅 $((sz/1024))KB，异常偏小，检查是否真写盘（/var/minis/workspace 会假成功）"
      fi
      if ! unzip -t "$apk" >/dev/null 2>&1; then
        echo "   ⚠️  警告: APK 压缩包损坏"
      fi
    fi
  else
    echo " 构建失败 (exit=$RC)，耗时 ${ELAPSED}s，日志: $LOG"
    echo " 排查提示:"
    echo "   - 看错误: grep -iE 'error|what went wrong' $LOG | head"
    echo "   - 依赖问题: android.sh build $PROJECT_DIR $TASK --refresh-deps"
    echo "   - 内存不足: android.sh build $PROJECT_DIR --no-daemon"
  fi
  echo "=========================================="
  exit "$RC"
}

# =============================================================================
# 子命令: clean
# =============================================================================
cmd_clean() {
  local PROJECT_DIR="${1:-$SELF_DIR/demo}"
  PROJECT_DIR="${PROJECT_DIR/#\~/$HOME}"
  if [ ! -f "$PROJECT_DIR/settings.gradle" ]; then
    echo "错误: $PROJECT_DIR 不是 Gradle 工程"; exit 2
  fi
  cd "$PROJECT_DIR"
  rm -rf build app/build app/.cxx .gradle 2>/dev/null
  echo "已清理: $PROJECT_DIR"
}

# =============================================================================
# 子命令: deps —— 安装构建依赖（系统升级 + 全套工具）
#   android.sh deps              安装依赖（不动系统已有版本）
#   android.sh deps --upgrade    先 apt-get upgrade 升级整个容器
#   android.sh deps --apt-mirror <url>   自定义 apt 源（默认保留现有配置）
# =============================================================================
# =============================================================================
# Node.js 安装（官网 tarball，非 apt）
#   apt 的 nodejs 是 18.x，太旧；而它被 19 个包反向依赖，不能卸。
#   所以新版装到 /opt/node24，由 env.sh 的 PATH 优先，
#   系统 node 保持原样（apt-mark hold 防止被升级替换）。
#   用法: _install_node [版本号，默认 24 最新 LTS]
# =============================================================================
_install_node() {
  local WANT="${1:-}"
  local ARCH NODE_VER TARBALL URL SHA_URL EXPECT SHA_ACT DEST

  case "$(uname -m)" in
    aarch64|arm64) ARCH="linux-arm64" ;;
    x86_64|amd64)  ARCH="linux-x64" ;;
    *) echo "[node] 不支持的架构: $(uname -m)" >&2; return 1 ;;
  esac

  if ! command -v curl >/dev/null 2>&1; then
    echo "[node] 需要 curl 才能下载" >&2; return 1
  fi

  # 未指定版本则查当前最新 LTS
  if [ -z "$WANT" ]; then
    WANT=$(curl -s --max-time 30 https://nodejs.org/dist/index.json 2>/dev/null | tr ',' '\n' \
           | grep -B0 '"lts":"' | head -1 | grep -o 'v[0-9][0-9.]*' | head -1)
    # 粗略兜底：24 系列当前 LTS
    [ -n "$WANT" ] || WANT="v24.22.1"
  fi
  NODE_VER="${WANT#v}"
  DEST="${NODE_HOME:-/opt/node24}"

  echo "[node] 目标版本: v$NODE_VER ($ARCH)  ->  $DEST"
  TARBALL="/tmp/node-v$NODE_VER-$ARCH.tar.xz"
  URL="https://nodejs.org/dist/v$NODE_VER/node-v$NODE_VER-$ARCH.tar.xz"

  if [ ! -s "$TARBALL" ]; then
    curl -# -L --max-time 900 -o "$TARBALL" "$URL" || { echo "[node] 下载失败" >&2; return 1; }
  fi

  # 校验 SHA256（能拿到就校验，拿不到给警告而不是静默跳过）
  SHA_URL="https://nodejs.org/dist/v$NODE_VER/SHASUMS256.txt"
  EXPECT=$(curl -s --max-time 60 "$SHA_URL" 2>/dev/null | grep "node-v$NODE_VER-$ARCH.tar.xz" | awk '{print $1}')
  if [ -n "$EXPECT" ]; then
    SHA_ACT=$(sha256sum "$TARBALL" | awk '{print $1}')
    if [ "$EXPECT" != "$SHA_ACT" ]; then
      echo "[node] ❌ SHA256 校验失败" >&2
      echo "        期望 $EXPECT" >&2
      echo "        实际 $SHA_ACT" >&2
      rm -f "$TARBALL"
      return 1
    fi
    echo "[node] SHA256 校验通过"
  else
    echo "[node] ⚠️  未能获取官方 SHA256，跳过校验" >&2
  fi

  mkdir -p "$DEST"
  tar -xJf "$TARBALL" -C "$DEST" --strip-components=1 || { echo "[node] 解压失败" >&2; return 1; }
  rm -f "$TARBALL"

  # 系统 node 加 hold，避免 apt upgrade 时被换掉引发 npm 警告
  if dpkg -l nodejs >/dev/null 2>&1; then
    apt-mark hold nodejs npm libnode109 >/dev/null 2>&1 || true
    echo "[node] 已 hold 系统 nodejs/npm/libnode109（防止被 apt 升级）"
  fi

  echo "[node] 安装完成"
  PATH="$DEST/bin:$PATH" node -v 2>/dev/null | sed 's/^/[node] node /'
  PATH="$DEST/bin:$PATH" npm -v  2>/dev/null | sed 's/^/[node] npm  /'
  echo "[node] 提示: source $ENV_SH 后 PATH 会优先用该版本"
}

cmd_deps() {
  local DO_UPGRADE=0 NODE_VER="" SKIP_CACHE=0 CACHE_FILE=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --upgrade|-u) DO_UPGRADE=1; shift ;;
      --node)       NODE_VER="${2:-}"; shift 2 ;;
      --node=*)     NODE_VER="${1#*=}"; shift ;;
      --no-cache)   SKIP_CACHE=1; shift ;;
      --cache-file) CACHE_FILE="${2:-}"; shift 2 ;;
      --cache-file=*) CACHE_FILE="${1#*=}"; shift ;;
      *) echo "未知参数: $1"; exit 2 ;;
    esac
  done

  echo "=== Android 构建环境依赖安装 ==="

  # ---- 1. 可选：升级容器 ----
  if [ "$DO_UPGRADE" -eq 1 ]; then
    echo ">>> [1/6] 升级系统软件包..."
    apt-get update 2>&1 | tail -2
    local UP_N
    UP_N=$(apt-get -s upgrade 2>/dev/null | grep -c '^Inst' || true)
    echo "    待升级: ${UP_N:-0} 个包"
    if [ "${UP_N:-0}" -gt 0 ]; then
      DEBIAN_FRONTEND=noninteractive apt-get upgrade -y \
        -o Dpkg::Options::="--force-confold" \
        -o Dpkg::Options::="--force-confdef" 2>&1 | tail -5
      echo "    升级完成"
    else
      echo "    已是最新"
    fi
  else
    echo ">>> [1/6] 跳过系统升级（加 --upgrade 可升级）"
  fi

  # ---- 2. apt 索引 ----
  if [ ! -d /var/lib/apt/lists ] || [ -z "$(ls -A /var/lib/apt/lists 2>/dev/null)" ]; then
    echo ">>> 更新 apt 索引..."
    apt-get update 2>&1 | tail -2
  fi

  # ---- 3. 安装工具（node 不在此列，见第 4 步）----
  local PKGS_CORE="cmake ninja-build build-essential pkg-config binutils"
  local PKGS_ARCH="tar gzip bzip2 xz-utils zstd zip unzip p7zip-full"
  local PKGS_NET="curl wget aria2 ca-certificates openssl"
  local PKGS_LANG="python3 python3-pip python3-venv git"
  local PKGS_MISC="file less vim-tiny procps"
  local PKGS="$PKGS_CORE $PKGS_ARCH $PKGS_NET $PKGS_LANG $PKGS_MISC"

  echo ">>> [2/6] 安装工具..."
  echo "    核心  : $PKGS_CORE"
  echo "    压缩  : $PKGS_ARCH"
  echo "    网络  : $PKGS_NET"
  echo "    语言  : $PKGS_LANG"
  echo "    其他  : $PKGS_MISC"
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    -o Dpkg::Options::="--force-confold" -o Dpkg::Options::="--force-confdef" \
    $PKGS 2>&1 | tail -5

  # ---- 4. Node.js（官网 tarball）----
  echo
  echo ">>> [3/6] Node.js"
  if [ -n "$NODE_VER" ] || [ ! -x "${NODE_HOME:-/opt/node24}/bin/node" ]; then
    _install_node "$NODE_VER"
  else
    echo "    已安装: node $("${NODE_HOME:-/opt/node24}/bin/node" -v 2>/dev/null) / npm $("${NODE_HOME:-/opt/node24}/bin/npm" -v 2>/dev/null)"
    echo "    更新版本: android.sh node <版本号，如 24.22.1>"
  fi

  # ---- 4. 还原 Gradle 依赖缓存（离线构建）----
  echo
  if [ "$SKIP_CACHE" -eq 1 ]; then
    echo ">>> [4/6] 跳过 Gradle 缓存还原（--no-cache）"
  else
    echo ">>> [4/6] Gradle 依赖缓存"
    local GUH="${GRADLE_USER_HOME:-$HOME/.gradle}"
    local HAVE_N
    HAVE_N=$(ls "$GUH/caches/modules-2/files-2.1" 2>/dev/null | wc -l || true)
    if [ "$HAVE_N" -gt 0 ]; then
      echo "    已有缓存: $HAVE_N 个依赖组，跳过还原"
      echo "    强制覆盖: android.sh cache import --force"
    else
      # 查找缓存包：显式指定 > 脚本目录 > 挂载目录
      local CF="$CACHE_FILE"
      if [ -z "$CF" ]; then
        for c in "$SELF_DIR/gradle-cache.tar.xz" \
                 "/mounts/构建环境/gradle-cache.tar.xz" \
                 "/mounts/构建环境/gradle-cache.txz"; do
          [ -f "$c" ] && { CF="$c"; break; }
        done
      fi
      if [ -n "$CF" ] && [ -f "$CF" ]; then
        echo "    找到缓存包: $CF ($(du -h "$CF" | cut -f1))"
        echo "    还原中（首次约 40~60 秒）..."
        if tar -xJf "$CF" -C "$(dirname "$GUH")" 2>/dev/null; then
          chmod -R u+rwX "$GUH" 2>/dev/null || true
          local GOT_N GOT_T
          GOT_N=$(ls "$GUH/caches/modules-2/files-2.1" 2>/dev/null | wc -l || true)
          GOT_T=$(ls "$GUH/caches/9.8.1/transforms" 2>/dev/null | wc -l || true)
          echo "    ✓ 还原完成: $GOT_N 个依赖组 / $GOT_T 个转换产物"
          echo "      现在可以离线构建: android.sh build <目录> --offline"
        else
          echo "    ⚠️  还原失败（包可能损坏或 xz 不可用），继续联网构建" >&2
        fi
      else
        echo "    未找到缓存包，跳过（首次构建需联网下载依赖）"
        echo "    可手动指定: android.sh deps --cache-file <路径>"
        echo "    或导出当前缓存: android.sh cache export"
      fi
    fi
  fi

  # ---- 5. 修复 SDK 内 x86_64 cmake/ninja ----
  echo
  echo ">>> [5/6] 修复 SDK 内 x86_64 cmake/ninja"
  # shellcheck disable=SC1090
  source "$ENV_SH" >/dev/null 2>&1 || true

  # ---- 6. 版本确认 ----
  echo
  echo ">>> [6/6] 版本确认"
  _v() { local c="$1" o; shift; o=$("$c" "$@" 2>&1 | head -1); printf "    %-10s %s\n" "$c" "${o:-未安装}"; }
  _v cmake --version
  printf "    %-10s %s\n" ninja "$(ninja --version 2>/dev/null || echo 未安装)"
  _v python3 -V
  printf "    %-10s %s (%s)\n" node "$(node -v 2>/dev/null || echo 未安装)" "$(command -v node 2>/dev/null)"
  printf "    %-10s %s\n" npm "$(npm -v 2>/dev/null || echo 未安装)"
  _v curl --version
  _v wget --version
  printf "    %-10s %s\n" aria2c "$(aria2c -v 2>/dev/null | head -1 | awk '{print $3}' || echo 未安装)"
  _v git --version
  printf "    %-10s %s\n" unzip "$(unzip -v 2>/dev/null | head -1 | awk '{print $2}' || echo 未安装)"
  printf "    %-10s %s\n" xz "$(xz --version 2>/dev/null | head -1 || echo 未安装)"
  printf "    %-10s %s\n" zstd "$(zstd --version 2>/dev/null | head -1 || echo 未安装)"
  echo "=== 完成 ==="
}

# =============================================================================
# 子命令: cache —— Gradle 依赖缓存打包 / 还原（离线构建用）
#   android.sh cache export [文件]   打包当前缓存（默认 ./gradle-cache.tar.xz）
#   android.sh cache import [文件]   还原缓存到 $GRADLE_USER_HOME
#   android.sh cache import [文件] --force   覆盖已有缓存
#   android.sh cache info            查看缓存现状
#
# 缓存内容：modules-2（下载的依赖）+ 9.8.1/transforms（AAR 解包/dex 产物）
# 还原后可用 --offline 构建，无需联网下载和转换依赖。
# =============================================================================
cmd_cache() {
  local ACT="${1:-}"; shift || true
  local FILE="" FORCE=0

  while [ $# -gt 0 ]; do
    case "$1" in
      --force|-f) FORCE=1; shift ;;
      *) [ -z "$FILE" ] && FILE="$1"; shift ;;
    esac
  done

  local GUH="${GRADLE_USER_HOME:-$HOME/.gradle}"

  case "$ACT" in
    info)
      echo "=== Gradle 缓存现状 ==="
      echo "  位置: $GUH"
      if [ ! -d "$GUH" ]; then
        echo "  状态: 不存在"
        return 0
      fi
      echo "  总大小: $(du -sh "$GUH" 2>/dev/null | cut -f1)"
      local deps trans
      deps=$(ls "$GUH/caches/modules-2/files-2.1" 2>/dev/null | wc -l || true)
      trans=$(ls "$GUH/caches/9.8.1/transforms" 2>/dev/null | wc -l || true)
      echo "  依赖组: $deps 个"
      echo "  转换产物: $trans 个"
      echo "  明细:"
      du -sh "$GUH/caches/modules-2" "$GUH/caches/9.8.1/transforms" 2>/dev/null \
        | sed 's/^/    /'
      ;;

    export)
      FILE="${FILE:-$PWD/gradle-cache.tar.xz}"
      if [ ! -d "$GUH" ]; then
        echo "错误: 缓存目录不存在: $GUH" >&2; return 1
      fi
      echo "=== 打包 Gradle 缓存 ==="
      echo "  来源: $GUH"
      echo "  目标: $FILE"
      echo "  （排除 daemon 日志、.lock 文件、notifications）"
      local SZ_BEFORE
      SZ_BEFORE=$(du -sm "$GUH" 2>/dev/null | cut -f1)
      tar -cJf "$FILE" \
        --exclude='.gradle/daemon' \
        --exclude='.gradle/.tmp' \
        --exclude='.gradle/notifications' \
        --exclude='*.lock' \
        -C "$(dirname "$GUH")" "$(basename "$GUH")" || {
          echo "打包失败" >&2; return 1; }
      echo
      printf "  原始: %sM  压缩后: %s\n" "$SZ_BEFORE" "$(du -h "$FILE" | cut -f1)"
      echo "  校验: $(tar -tJf "$FILE" 2>/dev/null | wc -l) 个条目"
      ;;

    import)
      if [ -z "$FILE" ]; then
        # 没指定文件时，在常见位置找
        for c in "$SELF_DIR/gradle-cache.tar.xz" \
                 "/mounts/构建环境/gradle-cache.tar.xz" \
                 "$PWD/gradle-cache.tar.xz"; do
          [ -f "$c" ] && { FILE="$c"; break; }
        done
      fi
      if [ -z "$FILE" ] || [ ! -f "$FILE" ]; then
        echo "错误: 找不到缓存包" >&2
        echo "  用法: android.sh cache import <文件.tar.xz> [--force]" >&2
        echo "  会在这些位置自动查找:" >&2
        echo "    $SELF_DIR/gradle-cache.tar.xz" >&2
        echo "    /mounts/构建环境/gradle-cache.tar.xz" >&2
        return 1
      fi

      # 已有缓存且非 force：提示而不是盲目覆盖
      if [ -d "$GUH/caches/modules-2" ] && [ "$FORCE" -eq 0 ]; then
        local n
        n=$(ls "$GUH/caches/modules-2/files-2.1" 2>/dev/null | wc -l || true)
        echo "缓存已存在（$n 个依赖组）: $GUH"
        echo "如需覆盖请加 --force"
        return 0
      fi

      echo "=== 还原 Gradle 缓存 ==="
      echo "  来源: $FILE"
      echo "  目标: $GUH"
      mkdir -p "$(dirname "$GUH")"
      tar -xJf "$FILE" -C "$(dirname "$GUH")" || {
        echo "解压失败" >&2; return 1; }
      chmod -R u+rwX "$GUH" 2>/dev/null || true
      echo
      echo "  完成。依赖组: $(ls "$GUH/caches/modules-2/files-2.1" 2>/dev/null | wc -l) 个"
      echo "  转换产物: $(ls "$GUH/caches/9.8.1/transforms" 2>/dev/null | wc -l) 个"
      echo
      echo "  提示: 现在可以离线构建"
      echo "    android.sh build <目录> --offline"
      ;;

    ""|-h|--help|help)
      sed -n '/^# 子命令: cache/,/^# ===/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' | head -12
      ;;

    *)
      echo "未知操作: $ACT" >&2
      echo "用法: android.sh cache {export|import|info} [文件] [--force]" >&2
      return 2
      ;;
  esac
}

# =============================================================================
# 子命令: env
# =============================================================================
cmd_env() {
  local CMAKE_BIN
  CMAKE_BIN=$(command -v cmake 2>/dev/null || true)
  echo "=== Android 构建环境 (Ubuntu 24.04 aarch64) ==="
  echo "ANDROID_HOME : $ANDROID_HOME"
  echo "NDK          : $ANDROID_NDK_HOME"
  echo "JAVA_HOME    : $JAVA_HOME"
  echo "Gradle       : $(gradle --version 2>/dev/null | grep '^Gradle')"
  echo "JDK          : $(java -version 2>&1 | grep -v Picked | head -1)"
  echo "CMake        : $(${CMAKE_BIN:-cmake} --version 2>/dev/null | head -1 || echo '未安装')"
  echo "Ninja        : $(ninja --version 2>/dev/null || echo '未安装')"
  echo "aapt2        : $(readelf -h "$AAPT2_OVERRIDE" 2>/dev/null | awk '/Machine/{print $2, $3}' || echo "$AAPT2_OVERRIDE")"
  echo "NDK clang    : $($ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$NDK_PREBUILT/bin/clang --version 2>/dev/null | head -1)"
  ls "$ANDROID_HOME/platforms" 2>/dev/null | sed 's/^/platform     : /'
}

# =============================================================================
# 分发
# =============================================================================
case "${1:-}" in
  new)   shift; cmd_new "$@" ;;
  build) shift; cmd_build "$@" ;;
  clean) shift; cmd_clean "$@" ;;
  env)   cmd_env ;;
  deps)  shift; cmd_deps "$@" ;;
  check) android_env_check ;;
  node)  shift; _install_node "$@" ;;
  cache) shift; cmd_cache "$@" ;;
  ""|-h|--help|help)
    sed -n '3,18p' "$0" | sed 's/^# \{0,1\}//'
    ;;
  *)
    echo "未知子命令: $1"; echo "用 '$0 help' 查看用法"; exit 2 ;;
esac
