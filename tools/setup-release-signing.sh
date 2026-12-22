#!/usr/bin/env bash
# 一键生成本地持久 Release 签名密钥库并上传到 GitHub Actions Secrets。
# 用法（在本机已安装 gh 并执行 gh auth login 后运行）：
#   bash tools/setup-release-signing.sh [owner/repo] [本地保存目录]
# 私钥与密码只保存在你指定的本地目录（权限 600/700），不会提交进仓库。
set -euo pipefail

REPO="${1:-LianXia233/TierPulse}"
OUT_DIR="${2:-$HOME/.tierpulse-signing}"
KEYSTORE="$OUT_DIR/tierpulse-release.jks"
ALIAS="tierpulse"

if ! command -v gh >/dev/null || ! command -v keytool >/dev/null; then
  echo "需要本机已安装 GitHub CLI (gh) 和 JDK keytool" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
chmod 700 "$OUT_DIR"

if [ ! -f "$KEYSTORE" ]; then
  STORE_PASS="$(openssl rand -hex 24)"
  KEY_PASS="$(openssl rand -hex 24)"
  keytool -genkeypair -keystore "$KEYSTORE" -storetype JKS \
    -keyalg RSA -keysize 4096 -validity 10950 -alias "$ALIAS" \
    -storepass "$STORE_PASS" -keypass "$KEY_PASS" \
    -dname "CN=TierPulse Release, OU=Mobile, O=TierPulse, C=CN" >/dev/null
  chmod 600 "$KEYSTORE"
  umask 077
  printf "store_password=%s\nkey_password=%s\nalias=%s\n" "$STORE_PASS" "$KEY_PASS" "$ALIAS" > "$OUT_DIR/signing-credentials.txt"
  echo "已生成新密钥库：$KEYSTORE（密码见同目录 signing-credentials.txt，请妥善离线备份）"
else
  if [ ! -f "$OUT_DIR/signing-credentials.txt" ]; then
    echo "已存在 $KEYSTORE 但缺少 $OUT_DIR/signing-credentials.txt，请手动设置 gh secret。" >&2
    exit 1
  fi
  STORE_PASS="$(sed -n 's/^store_password=//p' "$OUT_DIR/signing-credentials.txt")"
  KEY_PASS="$(sed -n 's/^key_password=//p' "$OUT_DIR/signing-credentials.txt")"
fi

base64 < "$KEYSTORE" | tr -d '\n' | gh secret set TIERPULSE_KEYSTORE_BASE64 --repo "$REPO"
printf '%s' "$STORE_PASS" | gh secret set TIERPULSE_KEYSTORE_PASSWORD --repo "$REPO"
printf '%s' "$ALIAS" | gh secret set TIERPULSE_KEY_ALIAS --repo "$REPO"
printf '%s' "$KEY_PASS" | gh secret set TIERPULSE_KEY_PASSWORD --repo "$REPO"

echo "4 个 Release 签名 Secrets 已上传到 $REPO。后续 CI 构建的 APK 将使用同一持久证书签名。"
