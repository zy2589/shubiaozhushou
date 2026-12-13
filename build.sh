#!/bin/bash
set -eu
cd "$(dirname "$0")"
base="鼠标助手.app/Contents"
mkdir -p "$base/MacOS" "$base/Resources"
mkdir -p "$base/Resources/zh-Hans.lproj"
echo '"CFBundleDisplayName" = "鼠标助手";' > "$base/Resources/zh-Hans.lproj/InfoPlist.strings"
osacompile -o "$base/Resources/Arrange.scpt" Arrange.applescript
swiftc -O -parse-as-library -module-cache-path "$TMPDIR/StrokeCache" *.swift -o "$base/MacOS/MouseHelper"
cat > "$base/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>NSAppleEventsUsageDescription</key><string>允许鼠标助手在你触发整理手势时刷新访达当前文件夹，按名称整理图标并开启网格吸附。</string>
<key>CFBundleIdentifier</key><string>local.lucas.MouseHelper</string>
<key>CFBundleExecutable</key><string>MouseHelper</string>
<key>CFBundleName</key><string>鼠标助手</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.9.6</string>
<key>CFBundleVersion</key><string>25</string>
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>CFBundleLocalizations</key><array><string>zh-Hans</string></array>
</dict></plist>
PLIST
codesign -fs - 鼠标助手.app
