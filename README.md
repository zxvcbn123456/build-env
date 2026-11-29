# build-env · GitHub 通用编译环境

仓库地址：https://github.com/zxvcbn123456/build-env

一个仓库把「编译」这件事一次性配好。以后任何项目丢进来，点一下就能出包，不用再折腾 runner、JDK、NDK、缓存。

## 已验证（全部实跑，不是"配置就位"）

| 类型 | 状态 | 证据 |
|---|---|---|
| C++ | ✅ | `build/hello` 产物回传执行 |
| Python | ✅ | 3.10 + 3.12 双版本矩阵，requirements 安装 |
| Node | ✅ | 20 + 22 双版本矩阵，npm 构建 |
| Go | ✅ | 1.22 静态二进制 |
| Java | ✅ | JDK 17 + 21 双版本矩阵，Maven 打 jar |
| Rust | ✅ | stable，release 二进制 166 KB |
| Android | ✅ | `Android APK` 与 `Universal Build` 两条路都出 `app-release.apk`；Secrets 配好后 CI 直接用**自己的密钥**签名，回传包 `apksigner verify` 证书 SHA-256 = `f8ba05c5…`（与 MT 的 番茄画大饼.bks 同一身份），已实机安装运行 |
| PRoot aarch64 | ✅ | 手机本机 `android.sh check` 14 项全绿，见 `proot/` |

## 里面有什么

| 文件 | 作用 | 触发方式 |
|---|---|---|
| `.github/workflows/build.yml` | 通用编译入口，7 种语言任选，支持自定义命令 | 手动（Actions 页面点 Run workflow） |
| `.github/workflows/android.yml` | Android 专用流水线，自动签名 + 打 tag 发 Release | push main / 手动 |
| `.github/workflows/ci.yml` | 多语言矩阵 CI，按文件存在性自动决定跑哪几个 | push / PR |
| `templates/` | 各语言最小可用工程骨架，复制即跑 | — |
| `scripts/smoke-test.sh` | 本地一键验证各语言工程能不能编译 | 手动执行 |
| `scripts/setup-android-sdk.sh` | 在 runner 上装 Android SDK（绕开已下架的 `tools` 包） | 被 android.yml / build.yml 调用 |
| `templates/android/` | 最小可编译 APK 工程（AGP 8.7.3 / Gradle 8.9 / API 35） | android.yml 的默认目标 |
| `proot/` | 手机 PRoot 容器里的 Android 构建环境一键安装 | `bash proot/bootstrap.sh` |

## Android 出包（最常用的那条路）

模板工程已验证能出包，直接借用它的 Gradle 配置改自己的 `app/`：

```bash
cp -r templates/android myapp
cd myapp
# 改 app/build.gradle.kts 里的 namespace / applicationId
# 改 app/src/main/ 下的代码
cd .. && git add myapp && git commit -m "add myapp" && git push
```

**方式一：放根目录**（`myapp` 里的内容直接放到仓库根）

- `gradlew` / `settings.gradle.kts` 在根 → 推 main 自动触发 `Android APK`
- 产物：run 页面底部 **Artifacts → apk-N**，里面是 `app-release.apk`
- 打 tag 自动挂 Release：`git tag v1.0 && git push --tags`

**方式二：放子目录**（多项目共存）

```bash
# Actions → Android APK → Run workflow
#   variant: Release
#   workdir: myapp
```

**方式三：项目在自己的仓库，复用这套流水线**

```yaml
name: Build APK
on: [push, workflow_dispatch]
jobs:
  apk:
    uses: zxvcbn123456/build-env/.github/workflows/android.yml@main
    with:
      variant: Release
    secrets: inherit          # 传递 KEYSTORE_* 给被调用方
```

模板 release 用 debug 签名，CI 出来能直接装。要换成自己的 key，按下面「Android 签名配置」填 Secrets，再在 `app/build.gradle.kts` 里读 `keystore.properties`。

## 五分钟上手

### 1. 把仓库弄到本地

```bash
git clone https://github.com/<你的用户名>/build-env.git
cd build-env
```

### 2. 验证环境（可选，但推荐跑一次）

```bash
bash scripts/smoke-test.sh
```

它会用 `templates/` 里的三个最小工程，走一遍 C++ / Python / Node 的编译，确认工具链没缺。

### 3. 跑一次云端编译

打开仓库 → **Actions** → 左侧选 `Universal Build` → 右上 **Run workflow**：

- `project_type` 选 `cpp`
- `workdir` 填 `templates/cpp`
- 点绿色按钮

约 1 分钟出结果，产物在本次 run 页面底部的 **Artifacts** 里。

## 以后怎么编译自己的项目

### 方式 A：直接丢进这个仓库（适合单项目）

```bash
cp -r /path/to/your/project ./myapp
git add myapp && git commit -m "add myapp" && git push
```

Actions → `Universal Build` → Run workflow → `project_type` 选对应类型、`workdir` 填 `myapp`。

### 方式 B：项目放在自己的仓库，调用这套工作流（适合多项目）

在项目仓库建 `.github/workflows/build.yml`：

```yaml
name: Build
on: [push, workflow_dispatch]
jobs:
  call:
    uses: <你的用户名>/build-env/.github/workflows/build.yml@main
    with:
      project_type: android
```

### 方式 C：项目仓库自己写专用流水线

直接抄 `.github/workflows/android.yml` 改路径，比通用版少很多判断，跑得更快。

## Android 签名配置

`android.yml` 会在 Secrets 齐备时自动签名，缺了就只出未签名包（不报错）。

### 1. 本地生成 keystore（已有就跳过）

```bash
keytool -genkeypair -v -keystore release.jks -keyalg RSA -keysize 2048 \
  -validity 10000 -alias mykey -storepass 你的密码 -keypass 你的密码 \
  -dname "CN=YourName, OU=Dev, O=Org, L=City, ST=State, C=CN"
```

### 1b. 如果手上是 MT 管理器的 .bks（BouncyCastle）

apksigner / Gradle 只认 .jks / .p12，先转一次（证书不变，只是换了容器）：

```bash
# 取一个 bcprov（keytool 读 BKS 需要）
curl -fsSL -o bcprov.jar \
  https://repo1.maven.org/maven2/org/bouncycastle/bcprov-jdk18on/1.78.1/bcprov-jdk18on-1.78.1.jar

keytool -importkeystore -noprompt \
  -srckeystore 番茄画大饼.bks -srcstoretype BKS -srcstorepass 456258 -srcalias "番茄画大饼" -srckeypass 456258 \
  -destkeystore release.p12 -deststoretype PKCS12 -deststorepass 456258 -destkeypass 456258 \
  -providerclass org.bouncycastle.jce.provider.BouncyCastleProvider -providerpath bcprov.jar

# 中文别名在 CI 的 keystore.properties 里容易出编码问题，改成纯 ASCII
keytool -changealias -keystore release.p12 -storetype PKCS12 -storepass 456258 \
  -alias "番茄画大饼" -destalias release
```

之后 `KEYSTORE_BASE64` 用 `release.p12` 的 base64，`KEY_ALIAS=release`。

### 2. 转成 base64

```bash
# Linux
base64 -w0 release.jks > keystore.b64
# macOS
base64 -i release.jks -o keystore.b64
```

### 3. 填进仓库 Secrets

Settings → Secrets and variables → Actions → New repository secret：

| Secret 名 | 值 |
|---|---|
| `KEYSTORE_BASE64` | `keystore.b64` 的全文（一行，无换行） |
| `KEYSTORE_PASSWORD` | storePassword |
| `KEY_ALIAS` | mykey |
| `KEY_PASSWORD` | keyPassword |

### 4. 让 Gradle 读这些值

项目 `app/build.gradle` 里加：

```gradle
def ksProps = new Properties()
def ksFile = rootProject.file("keystore.properties")
if (ksFile.exists()) ksProps.load(new FileInputStream(ksFile))

android {
    signingConfigs {
        release {
            storeFile     file(ksProps['storeFile'] ?: System.getenv("KEYSTORE_PATH") ?: "release.jks")
            storePassword ksProps['storePassword']
            keyAlias      ksProps['keyAlias']
            keyPassword   ksProps['keyPassword']
        }
    }
    buildTypes {
        release {
            signingConfig signingConfigs.release
            minifyEnabled false
        }
    }
}
```

`keystore.properties` 已在 `.gitignore` 里，不会被提交。

## 本机工具链（想本地编译时）

仓库不改你本机环境，但这里记一份标准版本，方便对齐：

```bash
# Android
JDK 17 · Android SDK (platform 34/35) · NDK 27.2.12479018 · CMake 3.22.1 · Gradle Wrapper

# C/C++
gcc 13 / clang 18 · cmake ≥ 3.22 · ninja

# 其它
Python 3.10–3.12 · Node 20/22 · Go 1.22 · Rust stable
```

## 手机上本地编译（PRoot aarch64）

不想走云端、要在手机上直接改包调试时用这套。一条命令装完 JDK21 / Gradle 9.8.1 / SDK API 37 / NDK r30 / Node 24：

```bash
git clone https://github.com/zxvcbn123456/build-env.git
cd build-env
bash proot/bootstrap.sh          # 已装部分自动跳过，可反复跑
source /opt/android-build/env.sh
android.sh check                 # 14 项自检
```

详细版本矩阵、9 条踩坑记录见 **[proot/README.md](proot/README.md)**。

两套环境的分工：云端 runner 出正式包（x86_64 Linux，快、干净）；PRoot 出调试包（aarch64 手机本机、能直接 adb 推到设备）。

## 常见问题

| 现象 | 原因 | 处理 |
|---|---|---|
| `Permission denied: ./gradlew` | 没执行权限 | 工作流里已 `chmod +x`，本地执行 `chmod +x gradlew` |
| `SDK location not found` | 缺 `local.properties` | 工作流已用 `ANDROID_HOME` 注入，本地写 `sdk.dir=/path/to/sdk` |
| `No such file: requirements.txt` | 路径不对 | 检查 `workdir` 是否指向真实目录 |
| 产物为空 | `if-no-files-found: warn` 只是警告 | 看「打包产物」这步日志，确认编译真的产出了文件 |
| 编译超 60 分钟 | 默认超时到顶 | 改 `timeout-minutes`，或用 Gradle/ccache 缓存 |
| Release 没挂包 | 不是 tag 触发 | `git tag v1.0 && git push --tags` |
| `Failed to find package 'tools'` | `android-actions/setup-android` 装已下架的 `tools` 包 | 已改用 `scripts/setup-android-sdk.sh`，别再用那个 action |
| `Unable to access jarfile gradle-wrapper.jar` | `.gitignore` 的 `*.jar` 把它吃了 | 已加 `!**/gradle/wrapper/gradle-wrapper.jar`，注意 `!` 后面要带 `**/` |
| APK 只有 6 KB | 模板工程就是空壳 | 正常，换成自己的代码后变大 |

## 免费额度参考

公开仓库的 Actions 完全免费不限分钟；私有仓库每月 2000 分钟（Linux 1x 计费）。`ubuntu-latest` 是 4 核 16G，单次编译 Android 中等项目约 5–8 分钟。
