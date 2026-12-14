#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="鼠标助手.app"
out="${1:-鼠标助手-0.9.9-中文版-arm64.dmg}"
stage=$(mktemp -d "$TMPDIR/MouseHelper.XXXXXXXX")
codesign --verify --strict "$app"
ditto "$app" "$stage/$app"
ln -s /Applications "$stage/应用程序"
cp 安装说明.txt "$stage/"
cp 原生命令核查.md "$stage/"
cp 截图标注说明.md "$stage/"
hdiutil create -volname "鼠标助手 0.9.9" -srcfolder "$stage" -fs HFS+ -format UDZO "$out"
hdiutil verify "$out"
