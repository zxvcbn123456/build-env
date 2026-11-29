#!/usr/bin/env bash
# 生成 APK 签名 keystore 并输出可直接贴进 GitHub Secrets 的 base64
# 用法: bash scripts/make-keystore.sh [别名] [密码]
set -euo pipefail

ALIAS="${1:-mykey}"
PASS="${2:-}"
OUT="${OUT:-release.jks}"

if [ -z "$PASS" ]; then
    read -rsp "设置 keystore 密码: " PASS; echo
    read -rsp "再输一次: " PASS2; echo
    [ "$PASS" != "$PASS2" ] && { echo "两次不一致"; exit 1; }
fi

if [ -f "$OUT" ]; then
    echo "$OUT 已存在，停止以免覆盖。换 OUT=xxx.jks 再跑。"
    exit 1
fi

keytool -genkeypair -v -keystore "$OUT" -keyalg RSA -keysize 2048 \
    -validity 10000 -alias "$ALIAS" \
    -storepass "$PASS" -keypass "$PASS" \
    -dname "CN=BuildEnv, OU=Dev, O=BuildEnv, L=City, ST=State, C=CN"

echo
echo "指纹:"
keytool -list -v -keystore "$OUT" -storepass "$PASS" | grep -E 'SHA1|SHA256|MD5' || true

echo
echo "===== base64（贴进 Secret: KEYSTORE_BASE64）====="
if base64 --help 2>&1 | grep -q -- '-w'; then
    base64 -w0 "$OUT" > keystore.b64
else
    base64 -i "$OUT" -o keystore.b64
fi
echo "已写入: $(pwd)/keystore.b64  ($(wc -c < keystore.b64) 字符)"
echo
echo "还需填的 Secrets:"
echo "  KEYSTORE_PASSWORD = $PASS"
echo "  KEY_ALIAS         = $ALIAS"
echo "  KEY_PASSWORD      = $PASS"
echo
echo "注意: keystore.b64 已被 .gitignore 忽略，不要提交。"
