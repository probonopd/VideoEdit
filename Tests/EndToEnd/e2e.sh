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
# Also needs ffmpeg, ffprobe and ImageMagick; see common.sh for the rest.

TEST_NAME=e2e
. "$(dirname "$0")/common.sh"

for tool in ffmpeg ffprobe import; do
  command -v "$tool" >/dev/null || fail "$tool is not installed"
done

# Seconds of a timecode HH:MM:SS:FF, frames dropped.
seconds_of() {
  echo "$1" | awk -F: '{ print $1 * 3600 + $2 * 60 + $3 }'
}

as_user mkdir "$WORK/media"
as_user ffmpeg -loglevel error -f lavfi -i testsrc=size=320x240:rate=25:duration=3 \
  -f lavfi -i sine=frequency=440:duration=3 -c:v libx264 -pix_fmt yuv420p \
  -c:a aac -shortest "$WORK/media/clip.mp4"

start_display
# The open panel starts in NSDefaultOpenDirectory, which it otherwise
# remembers from the last run; there the fixture is the only file.
launch_app -NSDefaultOpenDirectory "$WORK/media"


# Import: File > Import Media..., choose the fixture, Open.
choose_item File "Import Media..."
drive wait_until --class NSTableViewRow --text clip.mp4 --window "Import Media" \
  --timeout 10 >/dev/null || fail "Import Media panel did not open"
click_widget "$(widget_id NSTableViewRow clip.mp4 "Import Media")"
sleep 0.5
click_widget "$(widget_id NSButton Open "Import Media")"
# The panel is kept for reuse and stays in the widget tree after it closed.
# The media have arrived when the media browser hides both the button that an
# empty library shows and the one that stops the reading of files.
i=0
until [ "$(hidden_flag "Import Media...")$(hidden_flag Stop)" = 11 ]; do
  i=$((i + 1)); [ $i -lt 120 ] || fail "the media did not arrive"
  sleep 0.5
done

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

# The viewer shows the fixture's colour pattern, not a black frame.
VIEWER=$(drive get_full_tree | awk -F'\t' -v h="$SCREEN_H" '
  $2 == "VEViewerFrameView" {
    gsub(/[{}=;a-z]/, " ", $6); split($6, f, " +");
    printf "%dx%d+%d+%d\n", f[4], f[5], f[2], h - (f[3] + f[5]); exit }')
[ -n "$VIEWER" ] || fail "viewer not found"
VIEWER_LUMA=$(DISPLAY=$DISPLAY_NAME import -window root -crop "$VIEWER" +repage \
  -colorspace gray -format '%[fx:int(mean * 255)]' info:)
[ "$VIEWER_LUMA" -gt 40 ] || fail "the viewer is black (mean luma $VIEWER_LUMA)"
pass "the viewer shows the picture (mean luma $VIEWER_LUMA)"

# Hidden windows in which GNUstep caches drawn images; each holds a copy
# of the picture in the X server.
cache_windows() {
  drive get_full_tree | awk -F'\t' '$2 == "GSCacheW"' | wc -l
}

# Play: the playhead has to move.
CACHES_BEFORE=$(cache_windows)
PLAY=$(widget_id NSButton Play Untitled-1)
drive click "$PLAY" >/dev/null
sleep 1.5
TC=$(widget_text NSTextField ' / ')
[ "$(seconds_of "${TC% / *}")" -ge 1 ] || fail "playhead did not move ($TC)"
pass "playback reached ${TC% / *}"
sleep 2
# Every frame the viewer shows is a new picture; none of them may leave a
# cache window behind, or the X server holds a copy of every frame played.
CACHES_AFTER=$(cache_windows)
[ $((CACHES_AFTER - CACHES_BEFORE)) -le 2 ] ||
  fail "playing left $((CACHES_AFTER - CACHES_BEFORE)) image cache windows"
pass "playing left $((CACHES_AFTER - CACHES_BEFORE)) image cache windows"

# Tooltips explain what the technical terms mean, so they have to show up.
tip_windows() {
  DISPLAY=$DISPLAY_NAME xwininfo -root -tree |
    awk '/"Window"/ { split($(NF-1), s, /[x+]/); if (s[1] > 40 && s[2] < 60 && s[4] > 0 && s[3] > 0) n++ }
         END { print n + 0 }'
}
set -- $(center_of "$PLAY")
DISPLAY=$DISPLAY_NAME xdotool mousemove "$1" $(($2 - 150)) sleep 0.8
TIPS_BEFORE=$(tip_windows)
DISPLAY=$DISPLAY_NAME xdotool mousemove "$1" "$2" sleep 0.1 mousemove $(($1 + 2)) "$2" sleep 1.5
[ "$(tip_windows)" -gt "$TIPS_BEFORE" ] || fail "no tooltip appears over Play"
DISPLAY=$DISPLAY_NAME xdotool mousemove "$1" $(($2 - 150)) sleep 0.3
pass "a tooltip appears over Play"

# Export: File > Export..., output path, Export, wait for the result.
choose_item File Export...
drive wait_until --class NSButton --text Export --window "Export Movie" \
  --timeout 10 >/dev/null || fail "Export panel did not open"
# The output path is filled in already: the project's name in the test
# user's Movies folder, which is created on export if it is missing.
FIELD=$(drive get_full_tree | awk -F'\t' \
  '$2 == "NSTextField" && $10 == "Export Movie" && prev == "Save As:" { print $9; exit }
   $2 == "NSTextField" { prev = $3 }')
OUT=$(drive get "$FIELD")
case "$OUT" in
  /*/Untitled-1.mp4) OUTPUT_FILE=$OUT ;;
  *) fail "the output path is not filled in with the project name ($OUT)" ;;
esac
pass "the output path is filled in: $OUT"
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
