#!/bin/bash
set -eu
cd "$(dirname "$0")"
src="build/Mori Viewer.app"
dest="/Applications/Mori Viewer.app"
if [[ -e "$dest" || -L "$dest" ]]; then
  [[ ! -L "$dest" && "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" == com.stone.mori-viewer ]] || { echo "同名应用不匹配，停止安装"; exit 1; }
fi
./build.sh
codesign --verify --strict "$src"
stage=$(mktemp -d /Applications/.mori-viewer.XXXXXXXX)
mv "$src" "$stage/new.app"
if [[ -d "$dest" ]]; then mv "$dest" "$stage/old.app"; fi
if ! mv "$stage/new.app" "$dest"; then
  if [[ -d "$stage/old.app" ]]; then mv "$stage/old.app" "$dest"; fi
  exit 1
fi
codesign --verify --strict "$dest"
rm -rf "$stage/old.app"
rmdir "$stage"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$dest"
echo "Installed $dest"
