#!/bin/bash
set -e

APP_NAME="Camera Frequency Sync.app"
APP_DIR="/Applications/$APP_NAME"

echo "Stopping camera-frequency-sync..."
killall "camera-frequency-sync" 2>/dev/null || true

# Remove app bundle
if [ -d "$APP_DIR" ]; then
    echo "Removing $APP_DIR..."
    rm -rf "$APP_DIR"
fi

# Clean up legacy v1.x files
LEGACY_PLIST="$HOME/Library/LaunchAgents/com.jigfox.camera-frequency-sync.plist"
if [ -f "$LEGACY_PLIST" ]; then
    echo "Removing legacy LaunchAgent..."
    launchctl bootout gui/$(id -u)/com.jigfox.camera-frequency-sync 2>/dev/null || true
    rm -f "$LEGACY_PLIST"
fi

if [ -f "/usr/local/bin/camera-frequency-sync" ]; then
    echo "Removing legacy binary..."
    sudo rm -f "/usr/local/bin/camera-frequency-sync"
fi

# Clean up preferences
defaults delete com.jigfox.camera-frequency-sync 2>/dev/null || true

echo "Camera Frequency Sync uninstalled."
