#!/bin/bash
set -e

echo "Building camera-sync..."
swift build -c release

BINARY=".build/release/camera-sync"
INSTALL_PATH="/usr/local/bin/camera-sync"
PLIST_SRC="com.jigfox.camera-sync.plist"
PLIST_DST="$HOME/Library/LaunchAgents/com.jigfox.camera-sync.plist"

echo "Installing binary to $INSTALL_PATH..."
sudo cp "$BINARY" "$INSTALL_PATH"
sudo chmod 755 "$INSTALL_PATH"

echo "Installing LaunchAgent..."
mkdir -p "$HOME/Library/LaunchAgents"
cp "$PLIST_SRC" "$PLIST_DST"

# Unload if already loaded
launchctl bootout gui/$(id -u)/com.jigfox.camera-sync 2>/dev/null || true

echo "Loading LaunchAgent..."
launchctl bootstrap gui/$(id -u) "$PLIST_DST"

echo ""
echo "camera-sync installed and running!"
echo "  Binary:     $INSTALL_PATH"
echo "  LaunchAgent: $PLIST_DST"
echo "  Log:         /tmp/camera-sync.log"
echo ""
echo "To check status: launchctl print gui/$(id -u)/com.jigfox.camera-sync"
echo "To view logs:    tail -f /tmp/camera-sync.log"
