#!/bin/sh
# Builds the native macOS SwiftUI launcher bundle (`target/VIne.app`).
# Pass `--open` to launch `target/VIne.app` after building.
set -eu

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP="$ROOT/target/VIne.app"
MACOS="$APP/Contents/MacOS"
SRC="$ROOT/tools/macos/gui/VineLauncher.swift"

if ! command -v swiftc >/dev/null 2>&1; then
    echo "error: swiftc not found; install Xcode or Apple Command Line Tools" >&2
    exit 1
fi

mkdir -p "$MACOS"
swiftc -O -parse-as-library \
    -framework SwiftUI -framework AppKit \
    "$SRC" -o "$MACOS/VIneLauncher"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>VIneLauncher</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.eleshvaishnav.vine.launcher</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>VIne</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

codesign -f -s - "$APP" >/dev/null 2>&1 || true
echo "Built $APP"

if [ "${1:-}" = "--open" ]; then
    open "$APP"
fi
