#!/bin/sh
# Takes the README screenshots: builds a Debug app with demo data (scripted ProPresenter and Kefas,
# no real token, own settings), lets it photograph its own windows and copies the pictures to
# docs/screenshots. The snapshot build runs outside the sandbox and under its own bundle id, so it
# can write the pictures here and never touches the installed app or its settings.
set -eu

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
mkdir -p build docs/screenshots

cat > build/Snapshot.entitlements <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.network.client</key><true/></dict></plist>
EOF

xcodegen generate >/dev/null
xcodebuild -scheme KefasBridge -configuration Debug -derivedDataPath build/SnapshotData build \
    PRODUCT_BUNDLE_IDENTIFIER=io.github.jopterhorst.ProPresenterKefasBridge.snapshots \
    CODE_SIGN_ENTITLEMENTS="$root/build/Snapshot.entitlements" \
    > build/snapshots.log 2>&1 || {
        grep -E "error:|BUILD FAILED" build/snapshots.log >&2
        echo "Build failed, full log: build/snapshots.log" >&2
        exit 1
    }

out="$root/build/snapshots"
rm -rf "$out"
# Launched through LaunchServices (not from this shell), so the snapshot build asks for Screen
# Recording itself instead of borrowing the terminal's permission. Allow it once in System
# Settings › Privacy & Security › Screen & System Audio Recording; without it the pictures are
# drawn by the app's views and lack the glass.
open -W -n build/SnapshotData/Build/Products/Debug/KefasBridge.app --args -demo -snapshot "$out"
cat "$out/log.txt"
cp "$out"/*.png docs/screenshots/
echo "$root/docs/screenshots"
