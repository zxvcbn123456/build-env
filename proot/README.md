# proot · 手机上的 Android 构建环境（PRoot Ubuntu 24.04 aarch64）

在手机 PRoot Ubuntu 容器里从零装一套完整的 Android 编译工具链，一条命令跑完，装完直接 `android.sh new` / `android.sh build` 出 APK。不依赖 Android Studio，不依赖 x86 机器。

跟仓库根目录那套（GitHub Actions 云端编译）是两条路：

| | 根目录 `build.yml` | 本目录 `bootstrap.sh` |
|---|---|---|
| 跑在哪 | GitHub 的 ubuntu-latest（x86_64） | 手机 PRoot 容器（aarch64） |
| 用途 | 项目放上去自动出包 | 本机离线编译、改包、调试 |
| 网络 | 走 GitHub 出口 | 走国内镜像（腾讯 SDK 源 / 清华 apt 源） |

## 版本矩阵（与实机一致）

| 组件 | 版本 | 安装位置 |
|---|---|---|
| 系统 | Ubuntu 24.04.3 LTS aarch64 (PRoot) | — |
| JDK | Temurin 21.0.13+9 LTS | `/opt/temurin21` |
| Gradle | 9.8.1 | `/opt/gradle/gradle-9.8.1` |
| Android SDK | build-tools 37.0.0 / platforms;android-37.0 / platform-tools | `/opt/android-sdk` |
| NDK | r30 (30.0.16248370，prebuilt 原生 linux-arm64) | `/opt/android-ndk-r30` |
| Node.js | 24.22.1 (npm 11.19.1) | `/opt/node24` |
| CMake / Ninja | 3.28.3 / 1.11.1（系统 aarch64 版） | `/usr/bin` |
| 工具脚本 | android.sh / env.sh / build.sh / new-project.sh | `/opt/android-build` |

生成工程的默认常量（`android.sh` 顶部）：AGP 9.4.0 · Kotlin 2.4.21 · Compose BOM 2026.09.00 · compileSdk 37 · minSdk 24 · targetSdk 37。

## 一键安装

```bash
# 0) 前提：PRoot 里已是 Ubuntu 24.04 aarch64，root 身份
uname -m            # 必须是 aarch64
id -u               # 必须是 0

# 1) 拿仓库
git clone https://github.com/zxvcbn123456/build-env.git
cd build-env

# 2) 装（已装的部分自动跳过，可反复跑）
bash proot/bootstrap.sh

# 3) 环境变量（新开的 shell 自动生效；当前 shell 手动 source 一次）
source /opt/android-build/env.sh

# 4) 验证
android.sh check
```

只要其中几块：

```bash
bash proot/bootstrap.sh --apt-only   # 只修 apt 源 + 装系统依赖
bash proot/bootstrap.sh --check      # 只做自检
FORCE=1 bash proot/bootstrap.sh      # 强制重装已存在组件
```

## 出包流程

```bash
source /opt/android-build/env.sh

android.sh new   ~/myapp com.myco.myapp MyApp    # 生成已适配 aarch64 的工程
android.sh build ~/myapp                          # assembleDebug → app/build/outputs/apk/debug/
android.sh build ~/myapp assembleRelease
android.sh clean ~/myapp

# 内存紧张 / 被 OOM kill
android.sh build ~/myapp --no-daemon --max-workers=1

# 离线构建（Gradle 依赖已缓存）
android.sh build ~/myapp --offline
```

兼容旧习惯的包装脚本：`build.sh <目录>`、`new-project.sh <目录> <包名> <应用名>`。

## 目录结构

```
proot/
├── bootstrap.sh              # 一键安装（apt源→JDK→Gradle→SDK→NDK→Node→脚本→自检）
├── README.md                 # 本文件
└── android-build/            # 装到 /opt/android-build 的工具脚本
    ├── android.sh            # 主脚本：new / build / clean / deps / check / node / cache
    ├── env.sh                # 环境变量 + aarch64 适配 + android_env_check()
    ├── build.sh              # 兼容包装 → android.sh build
    ├── new-project.sh        # 兼容包装 → android.sh new
    ├── gradle.properties     # 全局 Gradle 提速模板
    ├── local.properties.example
    └── README.txt            # 脚本原始详细说明
```

## bootstrap.sh 干了什么

| 阶段 | 动作 |
|---|---|
| 0 | 校验 aarch64 / Ubuntu / root；检测 dpkg 里的 amd64 外部架构并告警 |
| 1 | 给 `/etc/apt/sources.list.d/ubuntu.sources` 每段加 `Architectures: arm64`（备份原文件） |
| 2 | `apt-get install` cmake ninja build-essential 压缩工具 网络工具 python3 git 等 |
| 3 | 下载 Temurin JDK 21 tar.gz → `/opt/temurin21` |
| 4 | 下载 Gradle 9.8.1 zip → `/opt/gradle/gradle-9.8.1` |
| 5 | 腾讯镜像拉 commandlinetools → `sdkmanager` 装 platform-tools / build-tools;37.0.0 / platforms;android-37.0；补 `android-37 → android-37.0` 软链 |
| 6 | 腾讯镜像拉 `android-ndk-r30-linux.zip` → `/opt/android-ndk-r30` |
| 7 | Node 24 linux-arm64 tar.xz → `/opt/node24` |
| 8 | 复制 android-build 脚本到 `/opt/android-build`，生成 `/etc/profile.d/zz-android-build.sh` |
| 9 | `android_env_check` 14 项自检 |

可覆盖的变量（一般不用动）：

```bash
JDK_VER=21.0.13_9          # JDK 下载文件名里的版本
JDK_TAG=jdk-21.0.13%2B9    # Adoptium release tag（+ 要转义）
GRADLE_VER=9.8.1
CMDLINE_TOOLS_VER=16111833
BUILD_TOOLS_SDK=37.0.0
PLATFORM_SDK=android-37.0  # sdkmanager 包名
NDK_PKG=r30                # r30 / r29 / r28c
NODE_VER=24.22.1
SDK_BASE_URL=https://mirrors.cloud.tencent.com/AndroidSDK/
JDK_ROOT=/opt/temurin21  GRADLE_ROOT=...  SDK_ROOT=...  NDK_ROOT=...  NODE_ROOT=...  AB_HOME=/opt/android-build
```

## 踩过的坑（换机重装会再遇到）

**1. apt 全线 404**
系统误注册了 amd64 外部架构（`dpkg --print-foreign-architectures` 里有 amd64，还装了 7 个 amd64 基础库）。
解法：只给源加 `Architectures: arm64` 锁死，**不要动 dpkg 数据库、不要删包**（删了会连带拆掉依赖链）。

**2. SDK 里的 cmake 是 x86_64 的，native 编译直接崩**
AGP 发现 SDK 没有 cmake，会自动从 Google 仓库下载 cmake 3.22.1 —— 那是 x86_64 二进制，在 aarch64 上跑不了。
解法：`env.sh` 里的 `_fix_sdk_cmake()` 会扫描 `$ANDROID_HOME/cmake/*/bin/{cmake,ninja}`，用 `readelf` 判定是 x86 就软链到系统 aarch64 版。`source env.sh` 时自动执行。

**3. `env.sh` 硬检查 `platforms/android-37`（不带 .0）**
sdkmanager 装出来的是 `platforms/android-37.0`，脚本检查的是 `android-37`，不建软链就报缺 platform。
解法：bootstrap 第 5 步建 `android-37 → android-37.0` 软链。构建时会出 `[CXX5304] inconsistent location` 警告，无害。

**4. `GRADLE_OPTS` 里不能放 `--no-daemon`**
`GRADLE_OPTS` 优先级高于工程 `gradle.properties`，写死 `-Dorg.gradle.daemon=false` 会让 `daemon=true` 失效，每次构建重新 fork JVM，多花 20~30 秒。
需要临时关守护进程用 `android.sh build <dir> --no-daemon`。

**5. Gradle 缓存会存两份**
早先 `GRADLE_USER_HOME` 被设成 `/opt/android-build/.gradle`，导致 source 过的用那份、没 source 的用 `/root/.gradle`，同一批依赖各存 240M+。
现在统一回默认 `$HOME/.gradle`。

**6. `android.sh build --workers=1` 无效**
脚本不解析这个参数，会原样透传给 gradle 报 Unknown command-line option。限并发要用 `--max-workers=1`。

**7. 工程别放 `/workspace`（部分 PRoot 挂载点）**
Gradle 在那儿会假成功——任务全 UP-TO-DATE 但不写盘。放 `/opt` 或 `/root` 下。

**8. apt 超时被杀会留 dpkg 锁**
清进程 + `rm -f /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock` 后重跑。

**9. `dl.google.com` 在部分网络下不可达**
bootstrap 默认把 SDK 仓库指向腾讯镜像（`SDK_TEST_BASE_URL` + 直接下 NDK/cmdline-tools），不依赖 Google 域名。

## 验证记录

- `bash proot/bootstrap.sh` 全流程跑通，`android.sh check` 14 项全绿
- `android.sh new` + `android.sh build` 产出 AArch64 native 库的 debug APK，JNI 符号正常
- 重跑幂等：已装组件全部跳过，不重复下载

## Gradle 依赖缓存（离线构建用）

```bash
android.sh cache export            # 打包当前缓存 → gradle-cache.tar.xz
android.sh cache info              # 看现有缓存规模
android.sh cache import <文件>      # 还原（--force 覆盖）
```

缓存包体积较大，不随仓库提交。换机后先联网构建一次，`cache export` 存一份，之后可全程 `--offline`。
