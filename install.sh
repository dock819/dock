#!/bin/bash
set -e

TIMES=("$@")
[ ${#TIMES[@]} -eq 0 ] && TIMES=(08:00 23:00)

INTERVALS=""
for t in "${TIMES[@]}"; do
  [[ "$t" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || { echo "Bad time '$t': use HH:MM, e.g. 08:00"; exit 1; }
  h=$((10#${t%%:*})); m=$((10#${t##*:}))
  INTERVALS+="    <dict><key>Hour</key><integer>$h</integer><key>Minute</key><integer>$m</integer></dict>
"
done
RUN_AT="${TIMES[*]}"

REPO="$(cd "$(dirname "$0")" && pwd)"
SHOT="$REPO/bin/webcam_shot.sh"
CONF_DIR="$HOME/.config/webcam-cctv"
CONF="$CONF_DIR/config.env"
LOG="$HOME/Library/Logs/webcam-cctv.log"
LABEL="com.$(whoami).webcam-cctv"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

chmod +x "$SHOT" "$REPO"/tests/*.sh "$REPO"/uninstall.sh 2>/dev/null || true
command -v ffmpeg >/dev/null 2>&1 || echo "WARNING: ffmpeg not found. Install it: brew install ffmpeg"

mkdir -p "$CONF_DIR"
if [ ! -f "$CONF" ]; then
  cp "$REPO/config.example.env" "$CONF"
  chmod 600 "$CONF"
  echo "Created $CONF -- edit it and set PAR_URL before the first run."
fi
if grep -q '^RUN_AT=' "$CONF"; then
  sed -i '' "s/^RUN_AT=.*/RUN_AT=\"$RUN_AT\"/" "$CONF"
else
  echo "RUN_AT=\"$RUN_AT\"" >> "$CONF"
fi

mkdir -p "$HOME/Library/LaunchAgents" "$(dirname "$LOG")"
cat > "$PLIST" <<EOF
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
  </dict>
  <key>StartCalendarInterval</key>
  <array>
$INTERVALS  </array>
  <key>RunAtLoad</key><false/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
EOF
plutil -lint "$PLIST" >/dev/null

launchctl unload "$PLIST" 2>/dev/null || true
launchctl load "$PLIST"

echo "Installed $LABEL: runs daily at $RUN_AT"
echo "  script : $SHOT"
echo "  config : $CONF"
echo "  log    : $LOG"
echo "Test now with: $SHOT   (first run asks for camera permission)"
