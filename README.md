# build-env · GitHub 通用编译环境

仓库地址：https://github.com/zxvcbn123456/build-env

一个仓库把「编译」这件事一次性配好。以后任何项目丢进来，点一下就能出包，不用再折腾 runner、JDK、NDK、缓存。

## 已验证

| 类型 | 状态 | 说明 |
|---|---|---|
| C++ | ✅ 跑通 | 产物 `build/hello` 已下载回来执行验证 |
| Python | ✅ 跑通 | 3.12 + requirements 安装 |
| Node | ✅ 跑通 | 20.x，npm 构建 |
| Go | ✅ 跑通 | 1.22，静态二进制 |
| Android | ⚠️ 待项目 | 无 gradlew 时 guard 自动跳过，放项目后自动生效 |
| Java / Rust | ⚠️ 未实测 | 配置已就位，逻辑同 C++ |

## 里面有什么

| 文件 | 作用 | 触发方式 |
|---|---|---|
| `.github/workflows/build.yml` | 通用编译入口，7 种语言任选，支持自定义命令 | 手动（Actions 页面点 Run workflow） |
| `.github/workflows/android.yml` | Android 专用流水线，自动签名 + 打 tag 发 Release | push main / 手动 |
| `.github/workflows/ci.yml` | 多语言矩阵 CI，按文件存在性自动决定跑哪几个 | push / PR |
| `templates/` | 各语言最小可用工程骨架，复制即跑 | — |
| `scripts/smoke-test.sh` | 本地一键验证三类工程能不能编译 | 手动执行 |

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

## 常见问题

| 现象 | 原因 | 处理 |
|---|---|---|
| `Permission denied: ./gradlew` | 没执行权限 | 工作流里已 `chmod +x`，本地执行 `chmod +x gradlew` |
| `SDK location not found` | 缺 `local.properties` | 工作流已用 `ANDROID_HOME` 注入，本地写 `sdk.dir=/path/to/sdk` |
| `No such file: requirements.txt` | 路径不对 | 检查 `workdir` 是否指向真实目录 |
| 产物为空 | `if-no-files-found: warn` 只是警告 | 看「打包产物」这步日志，确认编译真的产出了文件 |
| 编译超 60 分钟 | 默认超时到顶 | 改 `timeout-minutes`，或用 Gradle/ccache 缓存 |
| Release 没挂包 | 不是 tag 触发 | `git tag v1.0 && git push --tags` |

## 免费额度参考

公开仓库的 Actions 完全免费不限分钟；私有仓库每月 2000 分钟（Linux 1x 计费）。`ubuntu-latest` 是 4 核 16G，单次编译 Android 中等项目约 5–8 分钟。
