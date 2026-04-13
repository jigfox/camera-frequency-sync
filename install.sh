#!/bin/bash
set -e

echo "Building camera-frequency-sync (release)..."
swift build -c release

BINARY=".build/release/camera-frequency-sync"
APP_NAME="Camera Frequency Sync.app"
APP_DIR="/Applications/$APP_NAME"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"

# Remove old LaunchAgent if present (from v1.x)
LEGACY_PLIST="$HOME/Library/LaunchAgents/com.jigfox.camera-frequency-sync.plist"
if [ -f "$LEGACY_PLIST" ]; then
    echo "Removing legacy LaunchAgent..."
    launchctl bootout gui/$(id -u)/com.jigfox.camera-frequency-sync 2>/dev/null || true
    rm -f "$LEGACY_PLIST"
fi

# Remove old binary if present (from v1.x)
if [ -f "/usr/local/bin/camera-frequency-sync" ]; then
    echo "Removing legacy binary..."
    sudo rm -f "/usr/local/bin/camera-frequency-sync"
fi

# Kill running instance if any
killall "camera-frequency-sync" 2>/dev/null || true

RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "Creating app bundle at $APP_DIR..."
mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR"

cp "$BINARY" "$MACOS_DIR/camera-frequency-sync"
chmod 755 "$MACOS_DIR/camera-frequency-sync"

cp "Info.plist" "$CONTENTS_DIR/Info.plist"
cp "AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"

echo ""
echo "Camera Frequency Sync installed to /Applications!"
echo ""
echo "  App: $APP_DIR"
echo ""
echo "Opening Camera Frequency Sync..."
open "$APP_DIR"
echo ""
echo "To enable Launch at Login, click the menu bar icon and toggle"
echo "'Launch at Login', or add it in System Settings > General > Login Items."
