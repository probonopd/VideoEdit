#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# End-to-end test of the built application: import a video through
# File > Import Media, put it into the film, play it, export it and check
# the exported file with ffprobe.
#
# Usage: Tests/EndToEnd/e2e.sh <display number> <test user>
#   e.g. Tests/EndToEnd/e2e.sh 77 uitest87
#
# The application runs as the given test user on its own Xvfb display, so
# that nothing touches the desktop or the recovery records, preferences and
# media library of the person running the test. Pick a display and a user
# no other test is using. Needs sudo, Xvfb, xdotool, ffmpeg, ffprobe and
# DriveUI.

set -eu

[ $# -eq 2 ] || { echo "usage: $0 <display number> <test user>" >&2; exit 2; }
N=$1
U=$2
DISPLAY_NAME=":$N"
SCREEN_W=1600
SCREEN_H=1000
DRIVE_UI=${DRIVE_UI:-/System/Library/Tools/drive_ui}
HERE=$(cd "$(dirname "$0")" && pwd)
APP="$HERE/../../VideoEdit.app/VideoEdit"
MAKEFILES=$(gnustep-config --variable=GNUSTEP_MAKEFILES)

FAILSHOT=/tmp/videoedit-e2e-$N-failure.png
fail() {
  echo "FAIL: $*" >&2
  # The work directory goes away on exit; keep what explains the failure.
  if [ -n "${APP_PID:-}" ]; then
    drive capture "$FAILSHOT" >/dev/null 2>&1 &&
      echo "screen at the failure: $FAILSHOT" >&2
    as_user cat "$WORK/app.log" > "/tmp/videoedit-e2e-$N-app.log" 2>/dev/null &&
      echo "application log: /tmp/videoedit-e2e-$N-app.log" >&2
  fi
  exit 1
}
pass() { echo "PASS: $*"; }

for tool in Xvfb xdotool ffmpeg ffprobe sudo; do
  command -v "$tool" >/dev/null || fail "$tool is not installed"
done
[ -x "$DRIVE_UI" ] || fail "$DRIVE_UI is not installed"
[ -x "$APP" ] || fail "build the application first ($APP is missing)"
[ ! -e "/tmp/.X11-unix/X$N" ] || fail "display $DISPLAY_NAME is already in use"
if pgrep -u "$U" -x VideoEdit >/dev/null; then
  fail "VideoEdit already runs as $U; that slot is taken"
fi

# The test user must be able to write here and read the fixture.
WORK=$(sudo -u "$U" mktemp -d /tmp/videoedit-e2e.XXXXXX)
XVFB_PID=
APP_PID=
cleanup() {
  set +e
  [ -n "$APP_PID" ] && sudo -u "$U" kill -9 "$APP_PID" 2>/dev/null
  [ -n "$XVFB_PID" ] && kill "$XVFB_PID" 2>/dev/null
  sudo -u "$U" rm -rf "$WORK"
}
trap cleanup EXIT INT TERM

as_user() { sudo -H -u "$U" env DISPLAY="$DISPLAY_NAME" "$@"; }
drive() { as_user "$DRIVE_UI" --pid "$APP_PID" "$@"; }

# Reads a widget's text by class and a pattern its text matches.
widget_text() {
  drive get_full_tree | awk -F'\t' -v c="$1" -v p="$2" \
    '$2 == c && $3 ~ p { print $3; exit }'
}

widget_id() {
  drive get_full_tree | awk -F'\t' -v c="$1" -v t="$2" -v w="$3" \
    '$2 == c && $3 == t && $10 == w { print $9; exit }'
}

# X11 coordinates of the centre of a widget's screen_frame; GNUstep's y
# grows upwards, X11's downwards.
center_of() {
  drive get_full_tree | awk -F'\t' -v id="$1" -v h="$SCREEN_H" '$9 == id {
      gsub(/[{}=;a-z]/, " ", $6); split($6, f, " +");
      printf "%d %d\n", f[2] + f[4] / 2, h - (f[3] + f[5] / 2); exit }'
}

# Seconds of a timecode HH:MM:SS:FF, frames dropped.
seconds_of() {
  echo "$1" | awk -F: '{ print $1 * 3600 + $2 * 60 + $3 }'
}

as_user mkdir "$WORK/media"
as_user ffmpeg -loglevel error -f lavfi -i testsrc=size=320x240:rate=25:duration=3 \
  -f lavfi -i sine=frequency=440:duration=3 -c:v libx264 -pix_fmt yuv420p \
  -c:a aac -shortest "$WORK/media/clip.mp4"

Xvfb "$DISPLAY_NAME" -screen 0 "${SCREEN_W}x${SCREEN_H}x24" -nolisten tcp \
  >/dev/null 2>&1 &
XVFB_PID=$!
i=0
until [ -e "/tmp/.X11-unix/X$N" ]; do
  i=$((i + 1)); [ $i -lt 50 ] || fail "Xvfb did not start"; sleep 0.1
done

# A record left by an earlier run that was killed would open the recovery
# alert in front of everything.
as_user sh -c '. "$0/GNUstep.sh"; rm -rf "$(gnustep-config \
  --variable=GNUSTEP_USER_LIBRARY)/ApplicationSupport/VideoEdit/Recovery"' \
  "$MAKEFILES"

# The open panel starts in NSDefaultOpenDirectory, which it otherwise
# remembers from the last run; there the fixture is the only file.
(as_user sh -c 'cd "$1" && . "$0/GNUstep.sh" && exec "$2" \
  -NSUseRunningCopy NO -GSTheme Eau -NSLanguages "(English)" \
  -NSDefaultOpenDirectory "$1/media" \
  -GSAppKitUserBundles "(\"/System/Library/Bundles/DriveUI.bundle\")" \
  > app.log 2>&1' "$MAKEFILES" "$WORK" "$APP"; :) 2>/dev/null &
i=0
until APP_PID=$(pgrep -n -u "$U" -x VideoEdit) &&
      [ -S "/tmp/driveui.$APP_PID.sock" ]; do
  i=$((i + 1)); [ $i -lt 60 ] || fail "VideoEdit did not start"; sleep 0.5
done
drive wait_until --class NSButton --text Play --timeout 30 >/dev/null ||
  fail "main window did not appear"
pass "application started"

# Import: File > Import Media..., choose the fixture, OK.
drive menu_invoke 1 3 >/dev/null
drive wait_until --class NSButton --text OK --window "Import Media" \
  --timeout 10 >/dev/null || fail "Import Media panel did not open"
# The column listing the directory's files is the rightmost matrix.
ROW=$(drive get_full_tree | awk -F'\t' -v h="$SCREEN_H" \
  '$2 == "NSMatrix" && $10 == "Import Media" {
      gsub(/[{}=;a-z]/, " ", $6); split($6, f, " +");
      if (f[2] >= x) { x = f[2]; y = f[3] + f[5] } }
   END { printf "%d %d\n", x + 40, h - y + 7 }')
set -- $ROW
DISPLAY=$DISPLAY_NAME xdotool mousemove "$1" "$2" mousedown 1 sleep 0.2 mouseup 1
sleep 0.5
OK=$(widget_id NSButton OK "Import Media")
set -- $(center_of "$OK")
DISPLAY=$DISPLAY_NAME xdotool mousemove "$1" "$2" mousedown 1 sleep 0.2 mouseup 1
# The panel is kept for reuse and stays in the widget tree after it closed;
# the next step shows whether the media arrived.
sleep 1

# Put it into the film from the media browser with the keyboard: click the
# first item (drawn by the view itself, so not in the widget tree), Return.
BROWSER=$(drive get_full_tree | awk -F'\t' '$2 == "VEMediaBrowserView" { print $9; exit }')
TOP=$(drive get_full_tree | awk -F'\t' -v h="$SCREEN_H" -v id="$BROWSER" '$9 == id {
      gsub(/[{}=;a-z]/, " ", $6); split($6, f, " +");
      printf "%d %d\n", f[2] + 60, h - (f[3] + f[5]) + 80; exit }')
set -- $TOP
DISPLAY=$DISPLAY_NAME xdotool mousemove "$1" "$2" mousedown 1 sleep 0.2 mouseup 1
sleep 0.5
DISPLAY=$DISPLAY_NAME xdotool key Return
i=0
until TC=$(widget_text NSTextField ' / ') && [ "${TC#* / }" = "00:00:03:00" ]; do
  i=$((i + 1)); [ $i -lt 20 ] || fail "film is not 3 s long after adding ($TC)"
  sleep 0.5
done
pass "clip imported and added, film is ${TC#* / }"

# Play: the playhead has to move.
PLAY=$(widget_id NSButton Play Untitled-1)
drive click "$PLAY" >/dev/null
sleep 1.5
TC=$(widget_text NSTextField ' / ')
[ "$(seconds_of "${TC% / *}")" -ge 1 ] || fail "playhead did not move ($TC)"
pass "playback reached ${TC% / *}"
sleep 2

# Export: File > Export..., output path, Export, wait for the result.
drive menu_invoke 1 10 >/dev/null
drive wait_until --class NSButton --text Export --window "Export Movie" \
  --timeout 10 >/dev/null || fail "Export panel did not open"
OUT="$WORK/export.mp4"
FIELD=$(drive get_full_tree | awk -F'\t' \
  '$2 == "NSTextField" && $10 == "Export Movie" && prev == "Output Path:" { print $9; exit }
   $2 == "NSTextField" { prev = $3 }')
drive click "$FIELD" >/dev/null
drive type "$FIELD" "$OUT" >/dev/null
[ "$(drive get "$FIELD")" = "$OUT" ] || fail "output path not typed"
drive click "$(widget_id NSButton Export "Export Movie")" >/dev/null
drive wait_until --text "Export Complete!" --timeout 120 >/dev/null ||
  fail "export did not complete"
pass "export completed"

# The file: 3 s, a video and an audio stream, and a picture that is not
# black (the fixture is a colour test pattern).
INFO=$(as_user ffprobe -v error -show_entries format=duration:stream=codec_type \
  -of default=noprint_wrappers=1 "$OUT")
echo "$INFO" | grep -q codec_type=video || fail "no video stream in $OUT"
echo "$INFO" | grep -q codec_type=audio || fail "no audio stream in $OUT"
DURATION=$(echo "$INFO" | sed -n 's/^duration=//p')
awk -v d="$DURATION" 'BEGIN { exit !(d > 2.9 && d < 3.1) }' ||
  fail "exported duration is $DURATION s"
LUMA=$(as_user ffmpeg -v error -ss 1 -i "$OUT" -frames:v 1 -vf scale=16:9,format=gray \
  -f rawvideo - | od -An -v -tu1 | awk '{ for (i = 1; i <= NF; i++) { s += $i; n++ } }
  END { print int(s / n) }')
[ "$LUMA" -gt 40 ] || fail "exported picture is black (mean luma $LUMA)"
pass "exported $DURATION s with video and audio, mean luma $LUMA"

echo "All end-to-end checks passed."
