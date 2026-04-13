#!/bin/bash
set -e

echo "Stopping camera-sync..."
launchctl bootout gui/$(id -u)/com.jigfox.camera-sync 2>/dev/null || true

PLIST_DST="$HOME/Library/LaunchAgents/com.jigfox.camera-sync.plist"
INSTALL_PATH="/usr/local/bin/camera-sync"

if [ -f "$PLIST_DST" ]; then
    echo "Removing LaunchAgent..."
    rm "$PLIST_DST"
fi

if [ -f "$INSTALL_PATH" ]; then
    echo "Removing binary..."
    sudo rm "$INSTALL_PATH"
fi

echo "camera-sync uninstalled."
