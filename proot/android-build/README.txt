/opt/android-build 构建脚本（Ubuntu 24.04 aarch64 / PRoot 适配版）
===============================================================

从 Alpine aarch64 版脚本适配而来，已在本机跑通 assembleDebug（产出 12M APK）。

## 文件清单

android.sh          主脚本
                      android.sh new   <目录> [包名] [应用名]   生成已适配的工程
                      android.sh build [目录] [task] [选项]     构建（默认 assembleDebug）
                      android.sh clean [目录]                   清理
                      android.sh env                            打印环境信息
                      android.sh check                          环境自检
                      android.sh deps [--upgrade] [--no-cache]  安装依赖 + 还原缓存
                          --cache-file <路径>                   指定缓存包
                      android.sh node [版本]                    安装/更新 Node.js
                      android.sh cache export/import/info       Gradle 缓存打包/还原/查看
build.sh            兼容包装 -> android.sh build
                      支持 <task> / <目录> / --no-daemon / --workers=N
                           --refresh-deps / --clean / --new / --help
new-project.sh      兼容包装 -> android.sh new
                      带包名格式、目录非空、应用名校验，报错信息更明确
env.sh              环境变量 + aarch64 适配（source 即生效）
                      另含 android_env_check() 自检函数
gradle.properties   全局 Gradle 配置模板（含全部提速项）
                      android.sh new 直接读它生成工程配置
local.properties    SDK / NDK 路径

## 用法

    source /opt/android-build/env.sh

    android.sh deps --upgrade                    # 首次：升级系统 + 装工具 + 还原缓存
    android.sh check                             # 确认环境全绿（14 项）

    android.sh new   ~/myapp com.myco.myapp MyApp
    android.sh build ~/myapp                     # 默认 assembleDebug
    android.sh build ~/myapp assembleRelease
    android.sh build ~/myapp --no-daemon         # 内存紧张 / 被 OOM kill 时
    android.sh clean ~/myapp

    # 离线构建（deps 已自动还原缓存，可直接离线）
    android.sh build ~/myapp --offline

    # 单独管理缓存
    android.sh cache info                        # 查看现状
    android.sh cache import                      # 手动还原
    android.sh cache export                      # 导出当前缓存

用兼容脚本（老习惯，效果相同）:

    source /opt/android-build/env.sh
    /opt/android-build/new-project.sh ~/myapp com.myco.myapp MyApp
    /opt/android-build/build.sh ~/myapp
    /opt/android-build/build.sh --no-daemon
    /opt/android-build/build.sh --help

## 环境版本（与 /opt 下的实际安装一致）

  JDK          Temurin 21.0.12.1      /opt/temurin21
  Gradle       9.8.1                  /opt/gradle/gradle-9.8.1
  AGP          9.4.0
  Kotlin       2.4.21
  Compose BOM  2026.09.00
  compileSdk   37   minSdk 24   targetSdk 37
  Build-Tools  37.0.0                 /opt/android-sdk/build-tools/37.0.0
  Platform     android-37 (API 37)    /opt/android-sdk/platforms/android-37
  NDK          r30 (30.0.16248370)    /opt/android-ndk-r30
  CMake        3.28.3（系统）          /usr/bin/cmake
  Ninja        1.11.1（系统）          /usr/bin/ninja
  aapt2        AArch64                build-tools/37.0.0/aapt2
  Node.js      24.22.1 LTS (Krypton)  /opt/node24   （系统 /usr/bin/node 仍为 18.x）
  npm          11.19.1                /opt/node24
  Python       3.12.3                 /usr/bin/python3

## AGP 9.x 的几个硬约束（踩过的坑，别改回去）

1. 不要再加 org.jetbrains.kotlin.android 插件
   AGP 9.0 起内置 Kotlin 支持，再加这个插件会直接构建失败：
     "The 'org.jetbrains.kotlin.android' plugin is no longer required
      for Kotlin support since AGP 9.0"
   本脚本模板已移除，只保留 org.jetbrains.kotlin.plugin.compose。

2. 没有 kotlinOptions {} 这个 DSL 了
   AGP 9.x 移除，用 compileOptions + jvmTarget 走 JavaVersion.VERSION_21。
   写 kotlinOptions 会报 "Could not find method kotlinOptions()"。

3. buildToolsVersion 必须显式锁定
   不写的话 AGP 会自己挑一个版本来下载（实测是 36.0.0）。
   模板里已写死 '37.0.0'，避免触发下载。

4. 平台目录必须是 android-37 且有完整元数据
   只扔一个 android.jar + build.prop 进去，AGP 不认（缺 source.properties /
   package.xml），会自己去 Google 下载一个 android-37.0 目录（注意带 .0）。
   正确内容至少包含：source.properties、package.xml、android.jar、build.prop、
   framework.aidl、data/、optional/、templates/、skins/ 等。

5. android.aapt2FromMavenOverride 必须指向本地 aarch64 aapt2
   否则 AGP 会从 Maven 拉 x86_64 的 aapt2，跑不起来。

## aarch64 的 CMake / Ninja 坑

SDK 压缩包里原本没有 cmake 目录。一旦工程用了 externalNativeBuild，
AGP 会从 Google 仓库自动下载 cmake（实测 3.22.1），而 Google 只提供
x86_64 版本 —— 在 aarch64 上直接 "cannot execute: required file not found"。

env.sh 里的 _fix_sdk_cmake 会：
  · 扫描 $ANDROID_HOME/cmake/*/bin 下所有版本目录（不限版本号）
  · 用 readelf 判断 ELF 架构，只替换 x86_64 的二进制
  · 软链到系统 /usr/bin/cmake、/usr/bin/ninja
  · shell 脚本类文件（d8、apksigner）不碰

所以换 AGP 版本导致下载新 CMake，不用改脚本，source env.sh 就自动修正。

原始 x86_64 二进制备份为 cmake.bak / ninja.bak，需要时可还原。

## 内存限制

PRoot 沙箱内存紧张（本机 ~1.9G 可用）。Gradle 默认堆太大会被 OOM kill：

  org.gradle.jvmargs=-Xmx768m -XX:MaxMetaspaceSize=384m -XX:+UseSerialGC

构建时建议加 --max-workers=1。模板里 JVM 参数已经按这个设定。

## 其他注意

· Gradle 在 /var/minis/workspace 下会假成功（任务全 UP-TO-DATE 但不写盘），
  工程要放在 /opt 之类的位置再构建。
· 构建后务必检查产物大小和 class 数量，只看 BUILD SUCCESSFUL 会被骗。
· 依赖仓库走阿里云镜像（settings.gradle 里已配），Google 直连不稳。
· activity-compose 1.14.0 目前只有 alpha，正式版用 1.13.0。

## 重置命令

    rm -rf /root/.gradle          # Gradle 依赖缓存（默认位置，约 765M）
    rm -rf /opt/android-build/demo # 示例工程（仅构建产物可删）

    # 只清构建产物、保留依赖缓存（更快）：
    rm -rf <工程目录>/{build,app/build,app/.cxx,.gradle}

    # 工具链本身不删（重装要重新解压 1.4G 离线包）

## 本机安装记录（2026-10-26，从 /mounts/构建环境 离线包安装）

安装位置与 env.sh 预期完全一致，直接 `source /opt/android-build/env.sh` 即可用：

  /opt/temurin21                    OpenJDK21U-jdk_aarch64_linux.tar.gz
  /opt/gradle/gradle-9.8.1          gradle-9.8.1-bin.zip
  /opt/android-sdk                  android-sdk-aarch64-linux-gnu-Ubuntu.tar.xz
  /opt/android-sdk/platforms/android-37
                                    platform-android-37.tar.gz（单独解压，SDK 包里没有 platforms）
  /opt/android-ndk-r30              android-ndk-r30-aarch64-linux-gnu-Ubuntu.tar.xz
  /opt/android-build/sdk-tools-static
                                    android-sdk-tools-static-aarch64.zip
  /opt/android-build                android-build-ubuntu-aarch64.tar.gz（脚本本体）
  系统: cmake 3.28.3 / ninja 1.11.1 / binutils(readelf)  apt 安装

与 README 原文的两处出入（已修正，勿回退）：

1. NDK 版本号不是 30.0.8778996，实际是 30.0.16248370
   写死会导致 [CXX1104] "NDK from ndk.dir ... version [30.0.16248370]
   which disagrees with android.ndkVersion [30.0.8778996]"。
   android.sh 已改为从 $ANDROID_NDK_HOME/source.properties 动态读取。

2. cmake 目录是首次构建时由 AGP 自动下载的（不是 SDK 包自带）
   下载下来的是 x86_64 二进制，首次构建报
   "Cannot run program /opt/android-sdk/cmake/3.22.1/bin/cmake: Exec failed"。
   按原设计执行一次 source env.sh 触发 _fix_sdk_cmake 软链到系统 cmake/ninja 即可，
   脚本逻辑本身没问题。全新机器上的顺序应为：
       android.sh new <dir> → android.sh build <dir>（失败）→ source env.sh → 再 build

验证结果：android.sh new + build 产出 12M app-debug.apk，
dex 5 个（最大 18M）、lib/arm64-v8a/libnative-lib.so 为 AArch64、
JNI 符号 Java_com_demo_hello_HelloAppActivity_nativeHello 正常导出。

## 2026-10-26 更新：依赖安装 + SDK 包合并

### 1. 系统与工具链

容器已升级，并预装全套工具（`android.sh deps --upgrade` 可复现）：

  系统升级    apt-get upgrade（42 个包）
  构建        cmake 3.28.3 / ninja 1.11.1 / build-essential / binutils
  压缩        tar gzip bzip2 xz-utils zstd zip unzip p7zip-full
  网络        curl 8.5.0 / wget 1.21.4 / aria2 1.37.0 / ca-certificates
  语言        python3 3.12.3 (+pip/venv) / git 2.43.0
              node v24.22.1 LTS + npm 11.19.1（官网 tarball -> /opt/node24，见更新 4）
  其他        file less vim-tiny procps

### 2. SDK 压缩包已合并 platform 与 cmake（重要）

`android-sdk-aarch64-linux-gnu-Ubuntu.tar.xz` 已重新制作（197M → 253M），
现在**一个包搞定**，不再需要单独解压 platform-android-37.tar.gz：

  android-sdk/platforms/android-37/    ← 已内置（含 source.properties、
                                          package.xml、android.jar、build.prop、
                                          framework.aidl、data/、optional/、
                                          skins/、templates/ 等完整元数据）
  android-sdk/cmake/3.22.1/bin/        ← 已内置，且 cmake/ninja/cpack/ctest
                                          全部软链到系统 aarch64 版
                                          （原包是 x86_64，首次构建会失败）

解压即用：
    tar -xJf android-sdk-aarch64-linux-gnu-Ubuntu.tar.xz -C /opt

已验证：仅用该包解压出的 SDK 做全新工程构建，38 个任务全部实际执行
（非 UP-TO-DATE），产出 12M APK，native 库 AArch64，JNI 符号正常。

旧包保留为 android-sdk-aarch64-linux-gnu-Ubuntu.tar.xz.old，确认无误后可删。
独立的 platform-android-37.tar.gz 已冗余，可删。

### 3. 新增/变更的子命令

    android.sh deps              安装全套依赖（不动系统已有版本）
    android.sh deps --upgrade    先 apt-get upgrade 再装依赖
    android.sh check             环境自检（工具版本一览，缺什么一目了然）
    android.sh env               打印关键路径（原有）

env.sh 新增 android_env_check() 函数，source 后可直接调用。

### 4. 全新机器安装顺序（已简化）

    tar -xJf android-sdk-....tar.xz        -C /opt   # 含 platform + cmake
    tar -xJf android-ndk-r30-....tar.xz    -C /opt
    tar -xzf  OpenJDK21U-....tar.gz        -C /opt && mv /opt/jdk-* /opt/temurin21
    unzip -q  gradle-9.8.1-bin.zip         -d /opt/gradle
    tar -xzf  android-build-....tar.gz     -C /opt/android-build
    android.sh deps          # 装系统依赖
    android.sh check         # 确认全绿
    android.sh new  /opt/myapp com.myco.myapp MyApp
    android.sh build /opt/myapp

不再需要"先 build 失败 → source env.sh 修复 → 再 build"这个绕圈，
因为 cmake 已在包里软链好。

## 2026-10-26 更新 2：构建提速（示例工程配置优化）

### 实测对比（7 核 / 2.6G 可用内存 / aarch64）

  场景                  原配置      优化后     提升
  增量构建（改 1 行）    48s        7~9s       ~6x
  干净构建              353s       56~62s      ~6x
  首次（重建配置缓存）    —         58~112s     —

注意"干净构建"指删掉 build/ 和 .gradle/，但仍复用
GRADLE_USER_HOME 下的构建缓存。真正全新机器上第一次构建
需要下载依赖 + 全量 dex，仍是 5~6 分钟，无法避免。

### 改了哪些项（都在 gradle.properties）

1. org.gradle.daemon=true（原 false）
   原配置每次构建重新拉起 JVM，约 13s 纯开销。

2. org.gradle.configuration-cache=true（新增）
   跳过 configuration 阶段（本工程实测 7.7s）和依赖解析
   （46.9s）。首次生成缓存，之后 "Reusing configuration cache"。

3. org.gradle.jvmargs：-Xmx768m + UseSerialGC
                    → -Xmx1280m + G1GC
   SerialGC 单线程回收拖慢编译；1280m 在 2.6G 可用内存下
   实测最低仍余 1.5G，没有再往上加（1536m 仅再快 1-2s，
   但干净构建时最低可用内存降到 1.6G，PRoot 下风险偏高）。

4. android.sync.suppressAgpWarnings 增加
   EXTERNAL_NATIVE_BUILD_CONFIGURATION
   这一项不只是消警告：加上后增量构建从 38s 降到 7~8s
   （AGP 不再每次重算 native build 配置）。

5. android.suppressUnsupportedCompileSdk=37
   消除 compileSdk 预览版警告噪音。

### 没有采用的方案（实测无效或有害）

  · org.gradle.workers.max=4      → 增量 9s，比不限制慢（7 核应放开）
  · -Xmx1536m                     → 增量 5s，但内存余量降到 1.6G，风险高
  · 移除 debugImplementation
    androidx.compose.ui:ui-tooling → 干净构建 69s，比保留（62s）更慢；
                                     该库并非瓶颈，dex 耗时主要在别处
  · 只开 configuration-cache 不开 daemon → 效果打折，两者要配合

### android.sh build 新增参数

    android.sh build <dir>                      默认（守护进程 + 配置缓存）
    android.sh build <dir> --no-daemon          内存紧张/OOM 时用
    android.sh build <dir> assembleRelease      指定 task
    android.sh build <dir> --refresh-deps       强制刷新依赖
    android.sh build <dir> --workers=4          限制并行度

构建结束会打印实际耗时，并对 APK 做两项自动校验：
大小异常偏小（<1MB）或 zip 损坏会给出警告，避免"假成功"。

### 模板与工程配置已统一

android.sh new 现在直接读 /opt/android-build/gradle.properties 作模板
（替换其中的 aapt2 路径），不再在脚本里硬编码第二份配置。
`android.sh build` 还会检查工程是否缺 aapt2 覆盖项，缺了自动补。

### 重要坑：GRADLE_OPTS 里的 daemon=false 会压制工程配置

原 env.sh 有一行：
    export GRADLE_OPTS="-Dorg.gradle.daemon=false -Dfile.encoding=UTF-8"

GRADLE_OPTS 是 Gradle 的**启动参数**，优先级高于工程 gradle.properties。
结果就是 gradle.properties 里写 daemon=true 完全无效，每次构建打出：

    To honour the JVM settings for this build a single-use Daemon process
    will be forked.  Daemon will be stopped at the end of the build

即每次重新 fork 一个用完就丢的 JVM，多花 20~30s。
这就是"明明配了 daemon=true 却还是慢"的原因。

已改为：
    export GRADLE_OPTS="${GRADLE_OPTS:--Dfile.encoding=UTF-8}"

修复前后对比（同一工程、同一份 gradle.properties）：

    修复前  增量 28~49s   （build 时出现 single-use Daemon）
    修复后  增量  7~9s    （守护进程正常复用）

要临时关守护进程，用 `android.sh build <dir> --no-daemon`，
不要改 GRADLE_OPTS。

## 2026-10-26 更新 3：build.sh / new-project.sh 完善

这两个原本只是 `exec android.sh` 的一行转发脚本，现在补齐了参数处理和校验。

### build.sh

原来的问题：只把 `$1` 当 gradle task 传，导致

    build.sh --help      → android.sh build <demo> --help   （把 --help 当 task）
    build.sh clean       → android.sh build <demo> clean    （把 clean 当 task 名）
    build.sh --no-daemon → 恰好被新解析器捡到，属碰巧可用，不保证

现在按首参数分发，其余原样透传：

    build.sh                            构建 demo（或 $PROJECT_DIR），assembleDebug
    build.sh <task>                     指定 gradle task，如 assembleRelease
    build.sh <目录> [task]              构建指定工程
    build.sh --no-daemon                透传（内存紧张时用）
    build.sh --workers=4                透传并行度
    build.sh --refresh-deps             强制刷新依赖
    build.sh --clean                    清理（等价 android.sh clean）
    build.sh --new <目录> [包名] [应用名]  新建（等价 android.sh new）
    build.sh --help                     显示帮助

判断"是不是目录"的标准：该路径存在且含 settings.gradle / settings.gradle.kts。
不是目录就当作 gradle task，构建默认工程。
无参数且 demo 不存在时，会打印"先生成工程"的明确提示而不是让 gradle 报错。

### new-project.sh

补上了建工程前的参数校验，错误信息比直接调 android.sh 清楚：

  · 缺目录          → 打印用法和示例
  · 包名格式错判    → 要求至少两段、每段字母开头、只含字母数字下划线
                      例：abc、com..app 会被拦下
  · 目录已存在非空  → 提前提示"换目录或先删除"，不再深入到 android.sh 才失败
  · 应用名为空/含控制字符 → 拦下（会破坏 AndroidManifest.xml）
  · com.example.app / com.android.*  → 给出"发布前请改名"的警告

两个脚本都加了 android.sh 存在性检查，环境没解压好时会明确报错，
而不是抛一个看不懂的 "command not found"。

### 验证

用真实环境跑通：
  new-project.sh 生成工程 → build.sh 首次构建 75s → 增量 5~7s
  build.sh --no-daemon 确认守护进程关闭、参数确实透传
各错误分支（缺参数、包名非法、目录非空）提示均符合预期。

## 2026-10-26 更新 4：Node.js / npm 升级

### 原先的问题

apt 装的 nodejs 是 v18.19.1 + npm 9.2.0（Ubuntu 24.04 自带）。
而且 apt 的 nodejs 被 19 个包反向依赖（libnode109、node-* 一堆），
**不能卸**，否则整片 node-* 包跟着断。

### 当前版本线（2026-10 实测查到的）

  主线   最新版本   自带 npm   LTS 代号   说明
  26     v26.12.1   11.20.0    -          Current，非 LTS
  24     v24.22.1   11.19.1    Krypton    ← 本次采用
  22     v22.23.4   10.9.9     Jod        仍在维护
  20     v20.20.2   10.8.2     Iron       维护期尾段

npm 独立最新版是 **12.2.1**（不是 10.x；10.9.9 是 Node 22 自带的那个）。

### 为什么选 24 而不是 26

- 26 是 Current 线，非 LTS。Node 官方只给 LTS 线长期安全更新，
  当前 26 会经历一次大版本跳跃才能进 LTS，生产用不合适。
- 24 (Krypton) 是当前活跃 LTS，npm 11.19.1 支持面最广。
- 若确实要 26，一条命令即可（脚本已参数化）：
      android.sh node 26.12.1

### 安装方式

不用 apt，用官网 tarball + SHA256 校验，装到 /opt/node24：

    /opt/node24            Node v24.22.1 / npm 11.19.1（AArch64）
    env.sh 里 NODE_HOME=/opt/node24，并把 $NODE_HOME/bin 放到 PATH 最前

系统 /usr/bin/node 保持 v18 不动，并用 apt-mark hold 锁住
nodejs / npm / libnode109，防止哪天 apt upgrade 把它换掉引发
"npm does not support Node.js v18" 这类警告。

新版 node 是自带静态链接的，ldd 不依赖系统 libnode，两者可安全共存。

### 新增命令

    android.sh node            安装/更新到当前最新 LTS
    android.sh node 26.12.1    指定版本
    android.sh deps --node 24.22.1   装依赖时顺带指定 node 版本

_install_node 的行为：
  · 自动识别架构（aarch64→linux-arm64，x86_64→linux-x64）
  · 下载后**必须**校验官方 SHA256，不匹配就删包报错
  · 拿不到 SHASUMS256.txt 时只给警告，不静默跳过
  · 解压后自动 apt-mark hold 系统 node，避免版本回退

### 验证

  node -v / npm -v        → v24.22.1 / 11.19.1，路径 /opt/node24/bin
  真实 npm install lodash → 成功，require 正常读到 4.18.1
  android.sh check        → 语言运行时一行会显示版本 + 来源路径
  Android 构建回归         → assembleDebug 正常（21s，配置缓存复用）

## 2026-10-26 更新 5：Gradle 缓存位置统一到 /root/.gradle

### 之前的问题

env.sh 里写死：
    export GRADLE_USER_HOME=/opt/android-build/.gradle

而 Gradle 的默认行为是 $HOME/.gradle（本机即 /root/.gradle）。
后果是**同一批依赖被存了两份**：

    带 source 的构建  → 写 /opt/android-build/.gradle
    直接跑 gradle     → 写 /root/.gradle

实测两份各 763M / 768M，modules-2 都是 240M，87 个依赖组完全重叠，
白白占了 1.5G。清理时删掉一份（/root 那份），但下次不带 source
直接跑又会重新长出来。

### 现在的做法

    export GRADLE_USER_HOME="${GRADLE_USER_HOME:-$HOME/.gradle}"

要点：

1. 默认值就是 $HOME/.gradle，与 Gradle 原生行为一致，
   不带 source 直接跑 gradle 也命中同一份缓存。
2. 尊重外部已设的值（先设 GRADLE_USER_HOME=/xxx 再 source，不会被覆盖）。
3. 做了 HOME 为空时的兜底（${HOME:-/root}）——某些非交互场景 HOME 会为空，
   否则 GRADLE_USER_HOME 会变成 "/.gradle" 这种坏值。

原有 /opt/android-build/.gradle 的 763M 内容已 cp -a 合并到 /root/.gradle，
再删除旧目录，**没有重新下载依赖**。

### 验证

    source env.sh 后   GRADLE_USER_HOME=/root/.gradle
    不 source          Gradle 默认 /root/.gradle   ← 两者一致了
    HOME 为空          /root/.gradle（兜底生效）
    GRADLE_USER_HOME=/custom 已预设   → 保持 /custom 不被覆盖

构建实测（hello-demo，依赖全部命中本地缓存，无网络下载）：

    第 1 次  45s   ← 守护进程冷启动
    第 2 次   6s
    第 3 次   7s

38 个任务中 36 个 up-to-date，正常。

### 顺带修的

android.sh 里"模板缺失时的兜底 gradle.properties" 之前与模板不同步，
缺了 MaxGCPauseMillis、configuration-cache.problems、
suppressUnsupportedCompileSdk、suppressAgpWarnings（最后一项是实测
把增量从 38s 降到 7s 的关键），已补齐。

README 的"重置命令"也已改成 /root/.gradle。

## 2026-10-26 更新 6：Gradle 依赖缓存可离线分发

### 目的

把已下载的依赖和已转换的产物打包，随环境一起分发。
新机器恢复后可直接 `--offline` 构建，省掉下载依赖 + 转换 AAR 的时间。

### 缓存包

    /mounts/构建环境/gradle-cache.tar.xz     317M（原始 768M，压缩比 41%）

包含两部分，缺一不可：

    caches/modules-2/files-2.1/     240M  下载下来的依赖（87 个组）
    caches/9.8.1/transforms/        493M  转换产物（1620 个目录）
                                          AAR 解包、dex、插桩后的 jar 都在这里

打包时排除了：daemon 日志、notifications、.tmp、所有 *.lock（共 1739 个
锁文件），这些没有移植价值，还会导致还原后权限/状态异常。

### 新增命令

    android.sh cache info              查看缓存现状（位置/大小/依赖组/转换数）
    android.sh cache export [文件]     打包当前缓存（默认 ./gradle-cache.tar.xz）
    android.sh cache import [文件]     还原到 $GRADLE_USER_HOME
    android.sh cache import --force    覆盖已有缓存

`cache import` 不带文件名时，会自动在这几个位置找：

    $SELF_DIR/gradle-cache.tar.xz
    /mounts/构建环境/gradle-cache.tar.xz
    $PWD/gradle-cache.tar.xz

已有缓存时默认**不覆盖**，只提示；加 `--force` 才覆盖。
这是防止误操作把新下载的缓存冲掉。

### 离线构建

`android.sh build` 的 `-*` 参数是透传的，所以 `--offline` 直接可用：

    android.sh build <目录> --offline
    android.sh build <目录> assembleRelease --offline

### 实测（清空缓存后完整走一遍）

    rm -rf /root/.gradle                 清空
    android.sh cache import              48s，从 /mounts 自动找到包
    → 依赖组 87 个，转换产物 1620 个

    android.sh new /tmp/fresh com.fresh.app FreshApp
    android.sh build /tmp/fresh --offline
    → BUILD SUCCESSFUL，84s，产出 12M APK，zip 校验通过

全程无网络下载、无依赖转换。

### 注意

1. 缓存与 Gradle 版本绑定。升级 Gradle（如 9.8.1 → 9.9）后，
   `caches/<版本号>/transforms` 路径会变，旧缓存包只能复用到
   `modules-2`（依赖 jar），转换产物要重新生成。届时重跑
   `android.sh cache export` 更新包即可。

2. 缓存与 AGP/Kotlin 版本绑定。改了 AGP 版本，transforms 会重算。

3. 还原后第一次构建仍需编译（Java/Kotlin → dex），这部分不受
   缓存影响，属于正常耗时（约 75~85s）。缓存省掉的是
   "下载依赖"和"AAR 转换"，不是编译本身。

## 2026-10-26 更新 7：deps 自动还原 Gradle 缓存

### 改动

`android.sh deps` 新增第 4 步，自动还原 Gradle 缓存。
新机器只要跑一条 `android.sh deps`，就同时完成：

    1. 系统升级（可选，--upgrade）
    2. 装全套工具
    3. 装 Node.js
    4. **还原 Gradle 依赖缓存**    ← 新增
    5. 修复 SDK 内 x86_64 cmake/ninja
    6. 版本确认

之后直接 `--offline` 构建，不用等下载依赖。

### 行为

    android.sh deps                     有缓存则跳过，无缓存自动还原
    android.sh deps --no-cache          完全跳过缓存步骤
    android.sh deps --cache-file <路径> 指定缓存包
    android.sh deps --upgrade           先升级系统

缓存包查找顺序（不指定 --cache-file 时）：

    $SELF_DIR/gradle-cache.tar.xz
    /mounts/构建环境/gradle-cache.tar.xz
    /mounts/构建环境/gradle-cache.txz

找不到包不会中断，只提示"首次构建需联网下载"，继续执行后续步骤。
解压失败同样只警告不中断（避免缓存问题把整个 deps 卡死）。

### 修的一个隐藏 bug

原来几处用 `X=$(ls 某目录 | wc -l)` 统计数量。在 `set -euo pipefail`
下，**目录不存在时 `ls` 返回退出码 2，会直接把脚本干掉**。
缓存清空后第一次跑 deps 就踩到了——`exit=2` 且没有任何错误提示，
非常难查。已全部改为 `... || true`，共 6 处。

### 顺带修的包名校验

测试时我自己写了个 `com.e2e.final`，构建报：

    Namespace 'com.e2e.final' is not a valid Java package name
    as 'final' is a Java keyword.

这个错误要到 evaluation 阶段才暴露，中间已经跑了一堆配置，很浪费时间。
现在 `android.sh new` 和 `new-project.sh` 都在生成工程前就拦截
Java 关键字（50 个，含 true/false/null），报错直接告诉你是哪个词。

验证：final / class / int / void / null / true 六个关键字全部拦下，
ok.co.app / nice.app.test 正常通过。

注：早先 `new-project.sh` 里用 `case "$_JAVA_KW" in *" $seg "*)` 匹配，
在多行字符串上不可靠（换行导致匹配失败，`class` 就漏了），
已改成嵌套循环逐词比较。

### 完整闭环实测

    rm -rf /root/.gradle                 清空缓存
    android.sh deps                      50s，自动找到并还原
                                         → 87 依赖组 / 1620 转换产物
    android.sh new /tmp/fin com.fin.app FinApp
    android.sh build /tmp/fin --offline
                                         BUILD SUCCESSFUL，77s，12M APK

全程零下载、零转换。
