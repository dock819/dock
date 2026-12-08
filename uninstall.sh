#!/bin/bash
# Remove the launchd job. Keeps your config (~/.config/webcam-cctv) and log.
LABEL="com.$(whoami).webcam-cctv"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
launchctl unload "$PLIST" 2>/dev/null || true
rm -f "$PLIST"
echo "Removed $LABEL."
echo "To also delete settings: rm -rf ~/.config/webcam-cctv"
