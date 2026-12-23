#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# End-to-end test of the screen recording: records the test display while
# keys and mouse are used, looks into the files, checks that typed text is
# written nowhere, takes the recording out of the film and back again, and
# exports it.
#
# Usage: Tests/EndToEnd/record.sh <display number> <test user>
#
# Also needs ffmpeg, ffprobe, xterm and pulseaudio, which runs only for this
# test with devices that do not exist: no real microphone is opened.

TEST_NAME=record
. "$(dirname "$0")/common.sh"

for tool in ffmpeg ffprobe xterm pulseaudio pactl; do
  command -v "$tool" >/dev/null || fail "$tool is not installed"
done

# Never a word that can be in a file for another reason.
SECRET=Zq7Xw9Jkv
x() { DISPLAY=$DISPLAY_NAME xdotool "$@"; }

HOME_DIR=$(getent passwd "$U" | cut -d: -f6)
FOLDER="$HOME_DIR/Videos/VideoEdit Recordings"
MARK=$WORK/begin
as_user touch "$MARK"
finish() {
  set +e
  [ -n "${SOUND_PID:-}" ] && sudo -u "$U" kill "$SOUND_PID" 2>/dev/null
  sudo -u "$U" find "$FOLDER" -type f -newer "$MARK" -delete 2>/dev/null
  cleanup
}
trap finish EXIT INT TERM

start_display
as_user mkdir -m 700 "$WORK/run"
as_user sh -c 'cat > "$0/sound.pa"' "$WORK" <<EOF
load-module module-native-protocol-unix socket=$WORK/run/native auth-anonymous=1
load-module module-null-sink sink_name=speakers
load-module module-null-sink sink_name=room
load-module module-remap-source source_name=headset master=room.monitor source_properties=device.description="Test-Headset"
set-default-sink speakers
set-default-source headset
EOF
(as_user env XDG_RUNTIME_DIR="$WORK/run" PULSE_RUNTIME_PATH="$WORK/run" \
  pulseaudio -n -F "$WORK/sound.pa" --exit-idle-time=-1 --daemonize=no \
  --use-pid-file=no >/dev/null 2>&1; :) &
i=0
until [ -S "$WORK/run/native" ]; do
  i=$((i + 1)); [ $i -lt 50 ] || fail "pulseaudio did not start"; sleep 0.1
done
SOUND_PID=$(pgrep -n -u "$U" -f "$WORK/sound.pa")
PULSE_SERVER=unix:$WORK/run/native
export PULSE_SERVER

# The program that is shown: white, the size of the screen, without a shell
# that would keep a history.
as_user xterm -bg white -fg black -b 0 -geometry 266x76+0+0 -e cat &
sleep 1

E2E_ENV="PULSE_SERVER=$PULSE_SERVER" \
launch_app -VECaptureSource "screen Entire Screen" \
  -VECaptureMicrophone headset -VECaptureComputerSound YES \
  -VECaptureShowsKeys YES -VECaptureCountdown 0 \
  -VECaptureFramesPerSecond 30 -VECaptureStopShortcut control+command+Escape

choose_item 1 "Record..."
drive wait_until --class NSButton --text "Start Recording" --timeout 10 \
  >/dev/null || fail "the recording panel did not open"
sleep 1
click_widget "$(drive get_full_tree | awk -F'\t' \
  '$2 == "NSButton" && $3 == "Start Recording" { print $9; exit }')"
i=0
until as_user find "$FOLDER" -name '1-picture.mkv' -size +0 2>/dev/null | grep -q .; do
  i=$((i + 1)); [ $i -lt 60 ] || fail "nothing is recorded"; sleep 0.25
done
pass "recording started"

# Whole seconds of the film.
film_seconds() {
  TC=$(widget_text NSTextField ' / ')
  echo "${TC#* / }" | awk -F: '{ print $1 * 3600 + $2 * 60 + $3 }'
}

# A demonstration: a password is typed, shortcuts are used, a click.
sleep 2
x mousemove 400 300 sleep 0.2 click 1 sleep 0.5
x type --delay 60 "$SECRET"
sleep 0.5
x key alt+s
sleep 2
x key alt+shift+z sleep 0.3 key alt+shift+z
sleep 2
x key ctrl+alt+Escape
i=0
until [ "$(film_seconds)" -gt 5 ]; do
  i=$((i + 1)); [ $i -lt 60 ] || fail "the recording is not in the film"
  sleep 0.5
done
FILM=$(film_seconds)
[ -z "${KEEP_SCREEN:-}" ] || drive capture "$KEEP_SCREEN" >/dev/null
pass "the shortcut stopped it, the film is $FILM s"

PICTURE=$(as_user find "$FOLDER" -name 'Screen Recording*.mkv' -newer "$MARK")
VOICE=$(as_user find "$FOLDER" -name 'Voice*.mka' -newer "$MARK")
COMPUTER=$(as_user find "$FOLDER" -name 'Computer Sound*.mka' -newer "$MARK")
[ -f "$PICTURE" ] && [ -f "$VOICE" ] && [ -f "$COMPUTER" ] ||
  fail "picture, voice and computer sound are not all there"
as_user find "$FOLDER" -name '*.recording' -newer "$MARK" | grep -q . &&
  fail "parts of the recording were left behind"
probe() { as_user ffprobe -v error -show_entries "$1" -of csv=p=0 "$2"; }
SIZE=$(probe stream=width,height,r_frame_rate "$PICTURE")
[ "$SIZE" = "$SCREEN_W,$SCREEN_H,30/1" ] || fail "the picture is $SIZE"
GAPS=$(probe packet=pts_time "$PICTURE" | sort -n |
  awk 'NR > 1 && $1 - p > 0.05 { n++ } { p = $1 } END { print n + 0 }')
[ "$GAPS" -eq 0 ] || fail "$GAPS frames are missing"
A=$(probe format=duration "$PICTURE")
for sound in "$VOICE" "$COMPUTER"; do
  B=$(probe format=duration "$sound")
  awk -v a="$A" -v b="$B" 'BEGIN { exit !(b - a < 0.05 && a - b < 0.05) }' ||
    fail "$sound is $B s long, the picture $A s"
done
pass "picture $SIZE, $A s without a gap, two sounds of the same length"

# VideoEdit is dark or grey where the shown program is white.
brightness() {
  as_user ffmpeg -v error $2 -i "$1" -frames:v 1 \
    -vf "crop=$3,scale=1:1:flags=area,format=gray" -f rawvideo - |
    od -An -v -tu1 | tr -d ' '
}
for at in "-ss 0" "-ss 1" "-sseof -0.05"; do
  LIGHT=$(brightness "$PICTURE" "$at" "1200:600:300:300")
  [ "$LIGHT" -gt 245 ] || fail "something covers the picture ($at: $LIGHT)"
done
pass "VideoEdit is not in the picture"

# Shortcuts are written down, typing is not: not even a letter of it.
EVENTS=${PICTURE%.mkv}.events
KEYS=$(as_user cat "$EVENTS" | awk '$2 == "key" { printf "%s %s;", $3, $4 }')
[ "$KEYS" = "8 s;12 z;12 z;" ] || fail "the events file has the keys $KEYS"
# The recovery record is written two seconds after the change.
sleep 3
as_user sh -c '. "$0/GNUstep.sh"; find "$(gnustep-config \
    --variable=GNUSTEP_USER_LIBRARY)/ApplicationSupport/VideoEdit/Recovery" \
    -type f' "$MAKEFILES" | grep -q . || fail "there is no recovery record"
files_with_secret() {
  as_user find "$HOME_DIR" /tmp -user "$U" -type f -newer "$MARK" \
    -exec grep -lai "$SECRET" {} + 2>/dev/null || :
}
look_for_secret() {
  FOUND=$(files_with_secret)
  [ -z "$FOUND" ] || fail "the typed text is in $FOUND"
}
look_for_secret
# The search would find it.
echo "$SECRET" | as_user tee "$WORK/planted" >/dev/null
[ "$(files_with_secret)" = "$WORK/planted" ] || fail "the search finds nothing"
as_user rm "$WORK/planted"
# The project as the user saves it.
x mousemove 700 60 click 1 sleep 0.3 key alt+s
drive wait_until --class NSButton --text Save --window "Save" --timeout 10 \
  >/dev/null || fail "the save panel did not open"
sleep 0.5
x key ctrl+a type --delay 30 "$WORK/film.veproject"
x key Return
i=0
until as_user find "$WORK" -maxdepth 1 -name 'film*' | grep -q .; do
  i=$((i + 1)); [ $i -lt 20 ] || fail "the project was not saved"; sleep 0.5
done
look_for_secret
pass "the typed text is in no file, the three shortcuts are"

# All of it is one step.
drive menu_invoke 2 0 >/dev/null
i=0
until [ "$(film_seconds)" -eq 0 ]; do
  i=$((i + 1)); [ $i -lt 20 ] || fail "undo left something in the film"
  sleep 0.5
done
drive menu_invoke 2 1 >/dev/null
i=0
until [ "$(film_seconds)" -eq "$FILM" ]; do
  i=$((i + 1)); [ $i -lt 20 ] || fail "redo did not bring it back"
  sleep 0.5
done
pass "one undo takes the recording out and redo brings it back"

choose_item 1 Export...
drive wait_until --class NSButton --text Export --window "Export Movie" \
  --timeout 10 >/dev/null || fail "Export panel did not open"
FIELD=$(drive get_full_tree | awk -F'\t' \
  '$2 == "NSTextField" && $10 == "Export Movie" && prev == "Save As:" { print $9; exit }
   $2 == "NSTextField" { prev = $3 }')
OUTPUT_FILE=$(drive get "$FIELD")
[ -n "$OUTPUT_FILE" ] || fail "there is no output path"
drive click "$(widget_id NSButton Export "Export Movie")" >/dev/null
drive wait_until --text "Export Complete!" --timeout 180 >/dev/null ||
  fail "export did not complete"
SIZE=$(probe stream=width,height "$OUTPUT_FILE" | head -1)
[ "${SIZE%,}" = "$SCREEN_W,$SCREEN_H" ] || fail "the exported film is $SIZE"
[ -z "${KEEP_EXPORT:-}" ] || cp "$OUTPUT_FILE" "$KEEP_EXPORT"

# The caption of the first shortcut is a dark plate in the lower middle,
# and the film reaches to the edges.
AT=$(as_user cat "$EVENTS" | awk '$2 == "key" { print $1 + 0.5; exit }')
PLATE=$(brightness "$OUTPUT_FILE" "-ss $AT" "60:30:$((SCREEN_W / 2 - 30)):$((SCREEN_H * 86 / 100 - 15))")
[ "$PLATE" -lt 200 ] || fail "the caption is not in the film ($PLATE)"
BEFORE=$(brightness "$OUTPUT_FILE" "-ss 0.2" "60:30:$((SCREEN_W / 2 - 30)):$((SCREEN_H * 86 / 100 - 15))")
[ "$BEFORE" -gt 245 ] || fail "a caption shows before the key ($BEFORE)"
# A ring lies around the click, at 400, 300, where the picture is white.
CLICK=$(as_user cat "$EVENTS" | awk '$2 == "click" { print $1 + 0.25; exit }')
RING=$(brightness "$OUTPUT_FILE" "-ss $CLICK" "4:4:$((400 + 25)):298")
[ "$RING" -lt 230 ] || fail "there is no ring around the click ($RING)"
EDGE=$(brightness "$OUTPUT_FILE" "-ss 1" "1200:4:200:0")
[ "$EDGE" -gt 200 ] || fail "there is a bar at the top of the film ($EDGE)"
pass "exported at $SIZE with the caption and the ring (brightness $BEFORE, then $PLATE, $RING)"

echo "All recording checks passed."
