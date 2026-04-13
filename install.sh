#!/bin/bash
set -e

echo "Building camera-sync (release)..."
swift build -c release

BINARY=".build/release/camera-sync"
APP_NAME="Camera Sync.app"
APP_DIR="/Applications/$APP_NAME"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"

# Remove old LaunchAgent if present (from v1.x)
LEGACY_PLIST="$HOME/Library/LaunchAgents/com.jigfox.camera-sync.plist"
if [ -f "$LEGACY_PLIST" ]; then
    echo "Removing legacy LaunchAgent..."
    launchctl bootout gui/$(id -u)/com.jigfox.camera-sync 2>/dev/null || true
    rm -f "$LEGACY_PLIST"
fi

# Remove old binary if present (from v1.x)
if [ -f "/usr/local/bin/camera-sync" ]; then
    echo "Removing legacy binary..."
    sudo rm -f "/usr/local/bin/camera-sync"
fi

# Kill running instance if any
killall "camera-sync" 2>/dev/null || true

echo "Creating app bundle at $APP_DIR..."
mkdir -p "$MACOS_DIR"

cp "$BINARY" "$MACOS_DIR/camera-sync"
chmod 755 "$MACOS_DIR/camera-sync"

cp "Info.plist" "$CONTENTS_DIR/Info.plist"

echo ""
echo "Camera Sync installed to /Applications!"
echo ""
echo "  App: $APP_DIR"
echo ""
echo "Opening Camera Sync..."
open "$APP_DIR"
echo ""
echo "To enable Launch at Login, click the menu bar icon and toggle"
echo "'Launch at Login', or add it in System Settings > General > Login Items."
