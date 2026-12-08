#!/bin/bash
SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
REPO="$(cd "$(dirname "$SCRIPT")/.." && pwd)"
CONF="${DOCK_CONFIG:-$HOME/.config/dock/config.env}"

log() { echo "$(date '+%F %T') $*"; }

env_par="$PAR_URL"; env_run="$RUN_AT"; env_cam="$CAMERA"; env_upd="$AUTO_UPDATE"; env_res="$RESOLUTION"
if [ -f "$CONF" ]; then
  . "$CONF"
fi
PAR_URL="${env_par:-$PAR_URL}"
RUN_AT="${env_run:-$RUN_AT}"
CAMERA="${env_cam:-${CAMERA:-auto}}"
AUTO_UPDATE="${env_upd:-${AUTO_UPDATE:-1}}"
RESOLUTION="${env_res:-${RESOLUTION:-1920x1080}}"
OCI_PREFIX="captures/"

self_update() {
  command -v git >/dev/null 2>&1 || { log "update skipped: git not found"; return 1; }
  git -C "$REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || { log "update skipped: $REPO is not a git checkout"; return 1; }
  git -C "$REPO" rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1 \
    || { log "update skipped: no upstream branch"; return 1; }

  local old new
  old="$(git -C "$REPO" rev-parse HEAD)"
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
  return 2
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

if [ "$AUTO_UPDATE" = "1" ] && [ -z "$DOCK_UPDATED" ]; then
  self_update
  if [ $? -eq 0 ]; then
    export DOCK_UPDATED=1
    exec /bin/bash "$SCRIPT" "$@"
  fi
fi

if [ -z "$PAR_URL" ]; then
  log "PAR_URL is not set: put it in $CONF or the environment"; exit 1
fi
case "$PAR_URL" in */o/) ;; *) PAR_URL="${PAR_URL%/}/" ;; esac

command -v ffmpeg >/dev/null 2>&1 || { log "ffmpeg not found (brew install ffmpeg)"; exit 1; }
command -v curl   >/dev/null 2>&1 || { log "curl not found"; exit 1; }

if ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellState" = Yes'; then
  log "skipped: lid is closed"
  exit 0
fi

if [ -z "${RUN_AT// /}" ]; then
  log "skipped: RUN_AT is empty"
  exit 0
fi
now=$(date '+%s'); on_time=0
for t in ${RUN_AT//,/ }; do
  sched=$(date -j -f '%H:%M:%S' "$t:00" '+%s' 2>/dev/null) || continue
  late=$(( now - sched ))
  if [ "$late" -ge 0 ] && [ "$late" -le 900 ]; then on_time=1; break; fi
done
if [ "$on_time" -eq 0 ]; then
  log "skipped: not a scheduled time (RUN_AT=$RUN_AT)"
  exit 0
fi

if [ "$CAMERA" = "auto" ]; then
  CAMERA="$(ffmpeg -hide_banner -f avfoundation -list_devices true -i "" 2>&1 \
    | sed -n '/video devices/,/audio devices/p' \
    | sed -nE 's/.*\] \[[0-9]+\] (.*)$/\1/p' \
    | grep -iE '^(MacBook.*Camera|FaceTime.*Camera.*)$' \
    | grep -iv 'desk view' | head -1)"
  if [ -z "$CAMERA" ]; then
    log "capture failed: built-in camera not found"
    exit 1
  fi
fi

tmpdir="$(mktemp -d -t webcam)"
trap 'rm -rf "$tmpdir"' EXIT
tmp="$tmpdir/shot.png"

captured=""; tried=""
for size in "$RESOLUTION" 1920x1080 1280x720; do
  case " $tried " in *" $size "*) continue ;; esac
  tried="$tried $size"
  if ffmpeg -loglevel error -f avfoundation -framerate 30 -pixel_format nv12 -video_size "$size" \
       -i "$CAMERA" -ss 0.5 -frames:v 1 -update 1 -y "$tmp" </dev/null 2>"$tmpdir/err"; then
    captured="$size"; break
  fi
done
if [ -z "$captured" ]; then
  cat "$tmpdir/err"
  log "capture failed (camera busy or no permission)"
  exit 1
fi
[ "$captured" != "$RESOLUTION" ] && log "note: $RESOLUTION not supported by this camera, used $captured"

object="${OCI_PREFIX}capture_$(date +%Y%m%d_%H%M%S)_$$.png"
if curl -fs -o /dev/null -H "Content-Type: image/png" --connect-timeout 10 --max-time 60 -T "$tmp" "${PAR_URL}${object}"; then
  log "uploaded $object"
else
  log "upload failed (dropped): network down or PAR expired"
  exit 1
fi
