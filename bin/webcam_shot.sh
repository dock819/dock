#!/bin/bash
# One-shot webcam capture -> OCI Object Storage upload. No loop; launchd runs it.
# Takes a single picture, uploads it, keeps nothing locally.
#
# Usage:
#   webcam_shot.sh [camera_index]   capture once (default camera 0)
#   webcam_shot.sh --update         only pull the newest version, then exit
#   webcam_shot.sh --version        print the installed version (git commit)
#
# Settings come from environment variables, or from the config file
# ~/.config/webcam-cctv/config.env (environment variables take priority):
#   PAR_URL      OCI Pre-Authenticated Request URL ending in /o/  (required)
#   RUN_AT       HH:MM the job is scheduled for; late catch-up runs are skipped
#   CAMERA       camera index (the first argument overrides it)
#   AUTO_UPDATE  1 (default) = git pull the newest version before each run; 0 = off

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
REPO="$(cd "$(dirname "$SCRIPT")/.." && pwd)"
CONF="${WEBCAM_CCTV_CONFIG:-$HOME/.config/webcam-cctv/config.env}"

log() { echo "$(date '+%F %T') $*"; }

# --- Load config (environment variables win over the file) ---------------------
env_par="$PAR_URL"; env_run="$RUN_AT"; env_cam="$CAMERA"; env_upd="$AUTO_UPDATE"
if [ -f "$CONF" ]; then
  # shellcheck disable=SC1090
  . "$CONF"
fi
PAR_URL="${env_par:-$PAR_URL}"
RUN_AT="${env_run:-$RUN_AT}"
CAMERA="${env_cam:-${CAMERA:-0}}"
AUTO_UPDATE="${env_upd:-${AUTO_UPDATE:-1}}"
OCI_PREFIX="captures/"

# --- Self-update ---------------------------------------------------------------
# Fast-forwards the git checkout to the newest commit on its upstream branch.
# Any failure (offline, no git, local edits) just keeps the current version.
self_update() {
  command -v git >/dev/null 2>&1 || { log "update skipped: git not found"; return 1; }
  git -C "$REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || { log "update skipped: $REPO is not a git checkout"; return 1; }
  git -C "$REPO" rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1 \
    || { log "update skipped: no upstream branch"; return 1; }

  local old new
  old="$(git -C "$REPO" rev-parse HEAD)"
  # Abort the fetch if the connection stalls below 1 KB/s for 15 s.
  if ! GIT_TERMINAL_PROMPT=0 GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=15 \
       git -C "$REPO" fetch --quiet 2>/dev/null; then
    log "update skipped: fetch failed (offline?)"; return 1
  fi
  if ! git -C "$REPO" merge --ff-only --quiet '@{u}' >/dev/null 2>&1; then
    log "update skipped: local changes prevent fast-forward"; return 1
  fi
  new="$(git -C "$REPO" rev-parse HEAD)"
  if [ "$old" != "$new" ]; then
    log "updated ${old:0:7} -> ${new:0:7}"
    return 0
  fi
  return 2   # already up to date
}

case "$1" in
  --version)
    git -C "$REPO" log -1 --format='%h %cd' --date=short 2>/dev/null || echo "unknown (not a git checkout)"
    exit 0 ;;
  --update)
    self_update; rc=$?
    [ "$rc" -eq 2 ] && log "already up to date"
    [ "$rc" -eq 1 ] && exit 1
    exit 0 ;;
  "") ;;
  *) CAMERA="$1" ;;
esac

# Update before capturing so fixes apply immediately. After a real update,
# restart once with the new script (WEBCAM_CCTV_UPDATED stops a loop).
if [ "$AUTO_UPDATE" = "1" ] && [ -z "$WEBCAM_CCTV_UPDATED" ]; then
  self_update
  if [ $? -eq 0 ]; then
    export WEBCAM_CCTV_UPDATED=1
    exec /bin/bash "$SCRIPT" "$@"
  fi
fi

# --- Checks --------------------------------------------------------------------
if [ -z "$PAR_URL" ]; then
  log "PAR_URL is not set: put it in $CONF or the environment"; exit 1
fi
case "$PAR_URL" in */o/) ;; *) PAR_URL="${PAR_URL%/}/" ;; esac

command -v ffmpeg >/dev/null 2>&1 || { log "ffmpeg not found (brew install ffmpeg)"; exit 1; }
command -v curl   >/dev/null 2>&1 || { log "curl not found"; exit 1; }

# Lid closed: camera is covered and off, so there's nothing to capture.
if ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellState" = Yes'; then
  log "skipped: lid is closed"
  exit 0
fi

# If the Mac was asleep at the scheduled time, launchd runs the missed job
# later, when it wakes (e.g. next morning). RUN_AT (HH:MM) lets us skip those
# late runs: only capture within 15 minutes after the scheduled time.
if [ -n "$RUN_AT" ]; then
  sched=$(date -j -f '%H:%M:%S' "$RUN_AT:00" '+%s')
  late=$(( $(date '+%s') - sched ))
  if [ "$late" -lt 0 ] || [ "$late" -gt 900 ]; then
    log "skipped: late run (scheduled $RUN_AT)"
    exit 0
  fi
fi

# --- Capture and upload --------------------------------------------------------
tmpdir="$(mktemp -d -t webcam)"
trap 'rm -rf "$tmpdir"' EXIT
tmp="$tmpdir/shot.jpg"

# Capture one frame (skip 0.5 s so exposure settles).
if ! ffmpeg -loglevel error -f avfoundation -framerate 30 -pixel_format nv12 \
       -i "$CAMERA" -ss 0.5 -frames:v 1 -y "$tmp" </dev/null; then
  log "capture failed (camera busy or no permission)"
  exit 1
fi

object="${OCI_PREFIX}capture_$(date +%Y%m%d_%H%M%S)_$$.jpg"
if curl -fs -o /dev/null --connect-timeout 10 --max-time 60 -T "$tmp" "${PAR_URL}${object}"; then
  log "uploaded $object"
else
  log "upload failed (dropped): network down or PAR expired"
  exit 1
fi
