#!/bin/bash
# 编译并打包 手边 Handy.app
# 用法: bash build.sh
set -euo pipefail
cd "$(dirname "$0")"

APP="Handy.app"
BIN_NAME="Handy"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> 编译 Swift 源码…"
swiftc -O -parse-as-library \
    Sources/*.swift \
    -o "$APP/Contents/MacOS/$BIN_NAME"

echo "==> 写入 Info.plist…"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>              <string>Handy</string>
    <key>CFBundleDisplayName</key>       <string>手边</string>
    <key>CFBundleIdentifier</key>        <string>io.dazhixian.handy</string>
    <key>CFBundleExecutable</key>        <string>Handy</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.3</string>
    <key>CFBundleVersion</key>           <string>4</string>
    <key>LSMinimumSystemVersion</key>    <string>14.0</string>
    <key>NSPrincipalClass</key>          <string>NSApplication</string>
    <key>NSHighResolutionCapable</key>   <true/>
    <key>LSApplicationCategoryType</key> <string>public.app-category.developer-tools</string>
    <key>CFBundleIconFile</key>          <string>AppIcon</string>
</dict>
</plist>
PLIST

# 图标（可选）：存在 icon.png 时转成 icns
if [ -f icon.png ]; then
    echo "==> 生成应用图标…"
    ICONSET=$(mktemp -d)/AppIcon.iconset
    mkdir -p "$ICONSET"
    for size in 16 32 128 256 512; do
        sips -z $size $size icon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z $double $double icon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
fi

echo "==> ad-hoc 签名…"
codesign --force --sign - "$APP"

echo "==> 完成: $(pwd)/$APP"