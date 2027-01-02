#!/bin/bash
set -eu
cd "$(dirname "$0")"
if [[ ${1:-} == --universal ]]; then set -- release --universal; fi
source ./variant.sh
mkdir -p "$app/Contents/MacOS"
bin="$app/Contents/MacOS/MoriViewer"
compile() {
  swiftc -O -target "$1-apple-macosx14.0" *.swift -o "$2"
}
if [[ ${2:-} == --universal ]]; then
  compile arm64 build/viewer-arm64
  compile x86_64 build/viewer-x86_64
  lipo -create build/viewer-{arm64,x86_64} -output "$bin"
else
  compile "$(uname -m)" "$bin"
fi
plist="$app/Contents/Info.plist"
cp Info.plist "$plist"
if [[ -e .git ]] && rev=$(git rev-parse --short=7 HEAD 2>/dev/null); then
  if [[ -n $(git status --porcelain) ]]; then rev="$rev-dirty"; fi
  plutil -insert SourceRevision -string "$rev" "$plist"
  remote=$(git remote get-url origin 2>/dev/null || true)
  case "${remote%.git}" in
    https://github.com/w8y56f/mori-viewer|git@github.com:w8y56f/mori-viewer)
      plutil -insert ProjectURL -string https://github.com/w8y56f/mori-viewer "$plist" ;;
  esac
fi
mkdir -p "$app/Contents/Resources"
if [[ $variant == dev ]]; then
  plutil -replace CFBundleIdentifier -string "$identifier" "$plist"
  plutil -replace CFBundleName -string "$name" "$plist"
  if [[ ! -f build/Dev.icns || Design/AppIcon.icns -nt build/Dev.icns || Tools/DevIcon.swift -nt build/Dev.icns ]]; then
    mkdir -p build/Dev.iconset
    swift Tools/DevIcon.swift
    iconutil -c icns build/Dev.iconset
  fi
  plutil -replace CFBundleIconFile -string Dev.icns "$plist"
  cp build/Dev.icns "$app/Contents/Resources/Dev.icns"
else
  cp Design/AppIcon.icns "$app/Contents/Resources/"
fi
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
