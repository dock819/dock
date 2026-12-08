# dock

A macOS tool that takes **a webcam photo at set times each day** (default 08:00 and 23:00) and uploads it
to **Oracle Cloud (OCI) Object Storage**. Nothing is kept on the Mac. It runs from
`launchd`, so no Terminal window needs to stay open. Before each run it
**updates itself** to the newest version in this repository.

## Features

- One landscape frame per run (1920×1080 by default), captured with `ffmpeg` after a 0.5 s delay so exposure can settle.
- Saved as lossless PNG: no JPEG compression, so no quality is lost.
- Uploads with a write-only Pre-Authenticated Request (PAR) URL. No OCI CLI or keys are needed.
- Skips the capture when the lid is closed, because the camera is covered.
- Skips late catch-up runs. If the Mac was asleep at the scheduled time, launchd
  runs the job when the Mac wakes. The script captures only within 15 minutes after one of the `RUN_AT` times.
- **Self-update:** before each capture it runs `git fetch` and fast-forwards to the
  newest commit, then restarts with the new code. If it is offline or the update
  fails, it keeps the current version and carries on.
- Secrets live outside the repo, in `~/.config/dock/config.env`.

## Requirements

- macOS on a MacBook (tested on MacBook Air M4; works with the 1080p FaceTime HD camera on MacBook Air M2)
- [Homebrew](https://brew.sh) `ffmpeg`: `brew install ffmpeg`
- `git` and `curl` (built into macOS)
- An OCI bucket and a PAR URL with write access (see below)

## Install

```bash
git clone https://github.com/dock819/dock.git ~/dock
cd ~/dock
./install.sh                  # daily at 08:00 and 23:00 (default)
# ./install.sh 23:00          # or choose your own times: ./install.sh 07:30 12:00 22:00
nano ~/.config/dock/config.env   # set PAR_URL=...
```

Install with `git clone`, not a zip download, so that self-update works.

Run it once by hand. The first run makes macOS ask for camera permission:

```bash
~/dock/bin/webcam_shot.sh
tail ~/Library/Logs/dock.log
```

## Configuration

Settings are read from environment variables first, then from
`~/.config/dock/config.env`:

| Variable      | Meaning                                                    | Default |
|---------------|------------------------------------------------------------|---------|
| `PAR_URL`     | OCI PAR URL ending in `/o/` (**required**, keep it private)| —       |
| `RUN_AT`      | Scheduled times, e.g. `"08:00 23:00"`; set by `install.sh` | unset = never skip |
| `CAMERA`      | `auto` = the Mac's built-in camera (found by name, so OBS / iPhone / external cameras are ignored), or an index / exact device name | `auto` |
| `RESOLUTION`  | Capture size; if the camera doesn't support it, falls back to 1920x1080, then 1280x720 | `1920x1080` |
| `AUTO_UPDATE` | `1` = update before each run, `0` = off                   | `1`     |

One-off example without a config file:

```bash
PAR_URL='https://.../o/' AUTO_UPDATE=0 bin/webcam_shot.sh
```

To list the sizes your camera supports:

```bash
ffmpeg -f avfoundation -video_size 1x1 -i 0 2>&1 | grep '@'
```

### Creating the PAR URL

OCI Console → Object Storage → your bucket → **Pre-Authenticated Requests** →
Create. Choose *Bucket*, *Permit object writes*, and set an expiry date. Copy the URL;
it ends in `/o/`.

## Commands

```bash
bin/webcam_shot.sh            # capture + upload once
bin/webcam_shot.sh 1          # use camera index 1 instead of the built-in camera
bin/webcam_shot.sh --update   # update to the newest version only
bin/webcam_shot.sh --version  # show installed commit
./uninstall.sh                # remove the launchd job
```

## Testing that it works while the Mac sleeps

```bash
tests/test_sleep_capture.sh 4
```

This creates a temporary launchd job a few minutes ahead and schedules a one-time
wake with `pmset`, which asks for your password. Then it puts the Mac to sleep. Afterwards, check
`~/Library/Logs/dock-TEST.log`.

## Example log

```
2026-12-08 17:58:43 uploaded captures/capture_20261208_175837_71998.png
2026-12-08 18:00:49 uploaded captures/capture_20261208_180044_72865.png
2026-12-08 22:59:58 updated 3f2a1c9 -> 8b41d07
2026-12-08 23:00:05 uploaded captures/capture_20261208_230000_80211.png
```

## Layout

```
bin/webcam_shot.sh        main script (capture, upload, self-update)
install.sh / uninstall.sh set up / remove the launchd job
config.example.env        config template (the real one is never committed)
tests/test_sleep_capture.sh  wake-from-sleep test
```
