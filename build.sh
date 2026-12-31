#!/bin/bash
# 构建 IconForge.app（Apple Silicon / arm64），输出到 dist/IconForge.app
set -euo pipefail
cd "$(dirname "$0")"

echo "==> swift build (release, arm64)"
swift build -c release --arch arm64 --disable-sandbox

BIN=".build/arm64-apple-macosx/release/IconForge"
if [ ! -f "$BIN" ]; then
  BIN=".build/release/IconForge"
fi

APP="dist/IconForge.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/IconForge"
cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> 生成 App 图标（--make-appicon）"
"$APP/Contents/MacOS/IconForge" --make-appicon "$APP/Contents/Resources/AppIcon.icns"

echo "==> ad-hoc 签名"
codesign --force --deep --sign - "$APP"

echo "==> 完成: $APP"
file "$APP/Contents/MacOS/IconForge"
codesign -dv "$APP" 2>&1 | grep -E "Identifier|Signature|Format" || true
