#!/bin/bash
set -eu
cd "$(dirname "$0")"
./build.sh release --universal
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
dmg="build/MoriViewer-$version-universal.dmg"
stage=$(mktemp -d)
mkdir "$stage/files" "$stage/mount"
trap 'if mount | grep -Fq " on $stage/mount "; then hdiutil detach "$stage/mount" || exit 1; fi; rm -rf "$stage"' EXIT
verify() {
  [[ $(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist") == com.stone.mori-viewer ]]
  codesign --verify --strict "$1"
  lipo "$1/Contents/MacOS/MoriViewer" -verify_arch arm64 x86_64
}
verify "build/Mori Viewer.app"
ditto "build/Mori Viewer.app" "$stage/files/Mori Viewer.app"
ln -s /Applications "$stage/files/Applications"
hdiutil create -srcfolder "$stage/files" -volname 'Mori Viewer' -format UDZO "$stage/viewer.dmg"
hdiutil verify "$stage/viewer.dmg"
hdiutil attach -readonly -nobrowse -mountpoint "$stage/mount" "$stage/viewer.dmg"
verify "$stage/mount/Mori Viewer.app"
hdiutil detach "$stage/mount"
mv "$stage/viewer.dmg" "$dmg"
shasum -a 256 "$dmg"
