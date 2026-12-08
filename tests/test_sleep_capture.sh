#!/bin/bash
set -e
MIN="${1:-4}"
[ "$MIN" -ge 2 ] 2>/dev/null || { echo "Use at least 2 minutes: $0 4"; exit 1; }

REPO="$(cd "$(dirname "$0")/.." && pwd)"
LABEL="com.$(whoami).dock-TEST"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SHOT="$REPO/bin/webcam_shot.sh"
LOG="$HOME/Library/Logs/dock-TEST.log"

FIRE_EPOCH=$(( ($(date '+%s') / 60 + MIN) * 60 ))
FIRE_H=$(date -r "$FIRE_EPOCH" '+%H')
FIRE_M=$(date -r "$FIRE_EPOCH" '+%M')
FIRE_CLK="$FIRE_H:$FIRE_M:00"
WAKE_CLK=$(date -r $((FIRE_EPOCH - 20)) '+%m/%d/%y %H:%M:%S')

: > "$LOG"

cat > "$PLIST" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$SHOT</string></array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    <key>AUTO_UPDATE</key><string>0</string>
    <key>RUN_AT</key><string>$FIRE_H:$FIRE_M</string>
  </dict>
  <key>StartCalendarInterval</key>
  <dict><key>Hour</key><integer>$FIRE_H</integer><key>Minute</key><integer>$FIRE_M</integer></dict>
  <key>RunAtLoad</key><false/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
PLISTEOF

launchctl unload "$PLIST" 2>/dev/null || true
launchctl load "$PLIST"

echo "Scheduling a one-time wake (enter your Mac password if asked)..."
sudo pmset schedule wake "$WAKE_CLK"

echo
echo "============================================================"
echo " TEST ARMED"
echo "   Mac wakes at : $WAKE_CLK"
echo "   Capture fires: $FIRE_CLK"
echo "   WATCH: the screen should stay BLACK the whole time."
echo
echo " After $FIRE_CLK, wake the Mac and run:"
echo "   cat $LOG"
echo "   pmset -g log | grep -iE 'DarkWake|Wake ' | tail -5"
echo "============================================================"
echo
echo "Remove the test job afterwards with:"
echo "   launchctl unload $PLIST && rm $PLIST"
echo
echo "Sleeping in 5 seconds. Do not touch the Mac until after $FIRE_CLK."
sleep 5
pmset sleepnow
