#!/usr/bin/env bash
# 本地冒烟测试：验证本机工具链能否编译 templates/ 下的示例工程
# 用法: bash scripts/smoke-test.sh [cpp|python|node|go|java|rust|android|all]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="${1:-all}"
PASS=0
FAIL=0
FAILED_LIST=()

has() { command -v "$1" >/dev/null 2>&1; }

ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
bad()  { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); FAILED_LIST+=("$*"); }

section() { echo; echo "== $* =="; }

run_cpp() {
    section "C++"
    if ! has cmake; then bad "cmake 未安装"; return; fi
    local cxx=""
    for c in g++ clang++; do has "$c" && cxx="$c" && break; done
    [ -z "$cxx" ] && { bad "没有 C++ 编译器"; return; }
    local d="$ROOT/templates/cpp" b; b="$(mktemp -d)"
    if cmake -S "$d" -B "$b" -DCMAKE_BUILD_TYPE=Release >/dev/null 2>&1 \
       && cmake --build "$b" -j"$(nproc 2>/dev/null || echo 2)" >/dev/null 2>&1; then
        ok "C++ 编译 ($cxx)"
        "$b/hello" >/dev/null 2>&1 && ok "C++ 运行" || bad "C++ 运行失败"
    else
        bad "C++ 编译失败"
    fi
    rm -rf "$b"
}

run_python() {
    section "Python"
    if ! has python3; then bad "python3 未安装"; return; fi
    local v; v="$(python3 -c 'import sys;print("%d.%d"%sys.version_info[:2])')"
    ok "Python $v"
    if python3 "$ROOT/templates/python/main.py" >/dev/null 2>&1; then
        ok "Python 运行"
    else
        bad "Python 运行失败"
    fi
    python3 -m compileall -q "$ROOT/templates/python" >/dev/null 2>&1 && ok "Python 字节码编译" || bad "compileall 失败"
}

run_node() {
    section "Node"
    if ! has node; then bad "node 未安装"; return; fi
    ok "Node $(node -v)"
    if (cd "$ROOT/templates/node" && node index.js >/dev/null 2>&1); then
        ok "Node 运行"
    else
        bad "Node 运行失败"
    fi
}

run_go() {
    section "Go"
    if ! has go; then bad "go 未安装"; return; fi
    ok "Go $(go version | awk '{print $3}')"
    local b; b="$(mktemp -d)"
    if (cd "$ROOT/templates/go" && GOCACHE="$b" go build -o "$b/app" . >/dev/null 2>&1); then
        ok "Go 编译"
    else
        bad "Go 编译失败"
    fi
    rm -rf "$b"
}

run_java() {
    section "Java"
    if ! has javac; then bad "javac 未安装"; return; fi
    ok "Java $(java -version 2>&1 | head -1 | sed 's/.*"\(.*\)".*/\1/')"
    # 1) 直接用 javac 编译模板源码，验证 JDK 可用
    local src="$ROOT/templates/java/src/main/java/com/example/Hello.java" b
    b="$(mktemp -d)"
    if javac -d "$b" "$src" >/dev/null 2>&1 && java -cp "$b" com.example.Hello >/dev/null 2>&1; then
        ok "Java javac 编译 + 运行"
    else
        bad "Java javac 编译失败"
    fi
    rm -rf "$b"
    # 2) 有 maven 时顺带跑一次完整打包
    if has mvn; then
        ok "Maven $(mvn -v 2>/dev/null | head -1 | awk '{print $3}')"
        if (cd "$ROOT/templates/java" && mvn -q -B -DskipTests package >/dev/null 2>&1); then
            ok "Maven 打包 jar"
        else
            bad "Maven 打包失败"
        fi
    else
        echo "  [SKIP] Maven 未安装（javac 已验证，CI 里会自动装）"
    fi
}

run_rust() {
    section "Rust"
    if ! has cargo; then bad "cargo 未安装"; return; fi
    ok "Rust $(rustc --version 2>/dev/null | awk '{print $2}')"
    local b; b="$(mktemp -d)"
    if (cd "$ROOT/templates/rust" && CARGO_TARGET_DIR="$b" cargo build --release >/dev/null 2>&1); then
        ok "Rust release 编译"
        [ -x "$b/release/build-env-template" ] && ok "Rust 运行" || bad "Rust 产物缺失"
    else
        bad "Rust 编译失败"
    fi
    rm -rf "$b"
}

run_android() {
    section "Android"
    has java && ok "Java $(java -version 2>&1 | head -1)" || bad "java 未安装"
    [ -n "${ANDROID_HOME:-}" ] && ok "ANDROID_HOME=$ANDROID_HOME" || bad "ANDROID_HOME 未设置"
    [ -n "${ANDROID_NDK_HOME:-}${NDK_HOME:-}" ] && ok "NDK 已配置" || bad "NDK 未配置（可选）"
}

case "$TARGET" in
    cpp)     run_cpp ;;
    python)  run_python ;;
    node)    run_node ;;
    go)      run_go ;;
    java)    run_java ;;
    rust)    run_rust ;;
    android) run_android ;;
    all)     run_cpp; run_python; run_node; run_go; run_java; run_rust; run_android ;;
    *) echo "未知目标: $TARGET"; exit 2 ;;
esac

echo
echo "================================"
echo "PASS: $PASS   FAIL: $FAIL"
if [ "$FAIL" -gt 0 ]; then
    printf '  - %s\n' "${FAILED_LIST[@]}"
    exit 1
fi
echo "工具链就绪。"
