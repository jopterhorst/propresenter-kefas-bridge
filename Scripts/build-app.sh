#!/bin/sh
# Builds the app (Release) into "build/ProPresenter Kefas Bridge.app".
# Signing follows Config/Local.xcconfig (Apple Development certificate); without that file the
# app is ad-hoc signed and the Keychain asks for access again after every rebuild.
# With --zip it also writes the release zip next to it.
set -eu

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
mkdir -p build

xcodegen generate >/dev/null
xcodebuild -scheme KefasBridge -configuration Release -derivedDataPath build/DerivedData build \
    > build/xcodebuild.log 2>&1 || {
        grep -E "error:|BUILD FAILED" build/xcodebuild.log >&2
        echo "Build failed, full log: build/xcodebuild.log" >&2
        exit 1
    }

app="build/ProPresenter Kefas Bridge.app"
rm -rf "$app"
cp -R build/DerivedData/Build/Products/Release/KefasBridge.app "$app"
codesign --verify --strict "$app"

if [ "${1:-}" = "--zip" ]; then
    version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
    zip="build/ProPresenter-Kefas-Bridge-$version-mac.zip"
    rm -f "$zip"
    ditto -c -k --keepParent "$app" "$zip"
    echo "$root/$zip"
fi
echo "$root/$app"
