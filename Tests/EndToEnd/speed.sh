#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# End-to-end test of the Clip menu: open a film with two clips, choose
# Clip > Speed > Fast 2x for the first with the mouse, undo and redo it,
# export the film and measure the exported file.
#
# Usage: Tests/EndToEnd/speed.sh <display number> <test user>
#   e.g. Tests/EndToEnd/speed.sh 77 uitest87
#
# Also needs ffmpeg, ffprobe, ImageMagick and python3; see common.sh for the rest.

TEST_NAME=speed
. "$(dirname "$0")/common.sh"

for tool in ffmpeg ffprobe import python3; do
  command -v "$tool" >/dev/null || fail "$tool is not installed"
done

mouse() { DISPLAY=$DISPLAY_NAME xdotool "$@"; }

wait_for_length() {
  i=0
  until TC=$(widget_text NSTextField ' / ') && [ "${TC#* / }" = "$1" ]; do
    i=$((i + 1)); [ $i -lt 20 ] || fail "$2: the film is ${TC#* / } long, not $1"
    sleep 0.5
  done
  pass "$2: the film is $1 long"
}

# Two clips of 4 s, one after the other.
as_user ffmpeg -loglevel error -f lavfi -i testsrc=size=320x240:rate=25:duration=4 \
  -f lavfi -i sine=frequency=440:duration=4 -c:v libx264 -pix_fmt yuv420p \
  -c:a aac -shortest "$WORK/clip.mp4"
as_user python3 - "$WORK" <<'P'
import plistlib, sys
d = sys.argv[1]
def clip(name, start):
    return {'unique-id': name, 'asset-id': 'clip', 'timeline-start': start,
            'source-in': 0.0, 'source-out': 4.0, 'speed': 1.0,
            'volume': 1.0, 'muted': False, 'opacity': 1.0}
def track(name, kind, media, i, clips):
    return {'uniqueID': name, 'kind': kind, 'mediaType': media, 'trackIndex': i,
            'muted': False, 'soloed': False, 'gain': 1.0, 'pan': 0.0,
            'height': 48.0, 'clips': clips}
film = {'project-version': 2, 'metadata': {}, 'subtitles': [],
  'settings': {'width': 320, 'height': 240, 'fps': 25.0},
  'assets': [{'unique-id': 'clip', 'name': 'clip.mp4', 'file-path': d + '/clip.mp4',
              'media-type': 0, 'duration-seconds': 4.0, 'width': 320, 'height': 240,
              'frames-per-second': 25.0, 'has-audio': True,
              'audio-sample-rate': 44100, 'audio-channels': 1}],
  'timeline': {'markers': [], 'tracks': [
    track('v2', 0, 0, 0, []),
    track('v1', 1, 0, 1, [clip('one', 0.0), clip('two', 4.0)]),
    track('a1', 2, 1, 2, []), track('t1', 3, 0, 3, [])]}}
plistlib.dump(film, open(d + '/film.veproject', 'wb'))
P

start_display
launch_app -GSFilePath "$WORK/film.veproject"
wait_for_length 00:00:08:00 "opened"

# Click the first clip: the storyline is the third track below the ruler.
TIMELINE=$(drive get_full_tree | awk -F'\t' -v h="$SCREEN_H" '
  $2 == "VETimelineView" {
    gsub(/[{}=;a-z]/, " ", $6); split($6, f, " +");
    printf "%d %d\n", f[2], h - (f[3] + f[5]); exit }')
[ -n "$TIMELINE" ] || fail "timeline not found"
set -- $TIMELINE
mouse mousemove $(($1 + 200)) $(($2 + 152)) mousedown 1 sleep 0.2 mouseup 1
sleep 1

# Clip > Speed > Fast 2x with the button held down, as in any menu. The
# menus are drawn by the toolkit, so their items are found on the screen
# by the frames the application reports for the menu windows.
menu_item() {
  i=0
  until ITEM=$(drive get_full_tree | awk -F'\t' -v t="$1" -v h="$SCREEN_H" '
      $2 == "NSMenuItem" && $3 == t {
        gsub(/[{}=;a-z]/, " ", $6); split($6, f, " +");
        printf "%d %d\n", f[2] + f[4] / 2, h - (f[3] + f[5] / 2); exit }') &&
      [ -n "$ITEM" ]; do
    i=$((i + 1)); [ $i -lt 10 ] || fail "$1 is not in the menu"; sleep 0.3
  done
  echo "$ITEM"
}

# Where the desktop's own menu bar runs it takes over the menus, and the
# application has none on the test display that a mouse could reach. The
# items are then invoked by their place.
MENU_BAR=$(drive get_full_tree | awk -F'\t' \
  '$2 == "NSMenuItem" && $3 == "Clip" { print "yes"; exit }')
[ -n "$MENU_BAR" ] ||
  echo "note: the desktop has the menu bar, menus are not tried with the mouse"

invoke() {
  PLACES=$(drive menu | awk -F'\t' -v a="$1" -v b="$2" -v c="${3:-}" '
    BEGIN { depth = 0; want[0] = a; want[1] = b; want[2] = c; last = c == "" ? 1 : 2 }
    $1 == depth && $3 == want[depth] {
      path = path " " $2; if (depth == last) { print path; exit } depth++; next }
    $1 < depth { exit }')
  [ -n "$PLACES" ] || fail "$* is not in the menu"
  drive menu_invoke $PLACES >/dev/null
  sleep 0.5
}

# choose Top Item [Sub item]
choose() {
  [ -n "$MENU_BAR" ] || { invoke "$@"; return; }
  AT=$(menu_item "$1") || exit 1
  mouse mousemove $AT mousedown 1 sleep 0.4
  AT=$(menu_item "$2") || exit 1
  mouse mousemove $AT sleep 0.4
  if [ $# -gt 2 ]; then
    AT=$(menu_item "$3") || exit 1
    mouse mousemove $AT sleep 0.4
  fi
  mouse mouseup 1
  sleep 0.5
}

# The viewer shows an edit at once, without moving the playhead.
VIEWER=$(drive get_full_tree | awk -F'\t' -v h="$SCREEN_H" '
  $2 == "VEViewerFrameView" {
    gsub(/[{}=;a-z]/, " ", $6); split($6, f, " +");
    printf "%dx%d+%d+%d\n", f[4], f[5], f[2], h - (f[3] + f[5]); exit }')
picture() {
  DISPLAY=$DISPLAY_NAME import -window root -crop "$VIEWER" +repage rgb:- | cksum
}
# On a busy machine the picture takes a moment.
undone() {
  for _ in 1 2 3 4 5 6 7 8; do
    [ "$(picture)" = "$BEFORE" ] && return 0
    sleep 0.25
  done
  return 1
}
BEFORE=$(picture)
choose Clip "Rotate and Flip" "Flip Horizontally"
[ "$(picture)" != "$BEFORE" ] || fail "flipping the clip did not change the viewer"
choose Edit "Undo Flip Horizontally"
undone || fail "undo did not bring the picture back"
pass "the viewer shows a flipped clip and its undo at once"

choose Clip Speed "Fast 2x"
wait_for_length 00:00:06:00 "Fast 2x"
choose Edit "Undo Change Speed"
wait_for_length 00:00:08:00 "Undo"
choose Edit "Redo Change Speed"
wait_for_length 00:00:06:00 "Redo"

choose File "Export..."
drive wait_until --class NSButton --text Export --window "Export Movie" \
  --timeout 10 >/dev/null || fail "Export panel did not open"
FIELD=$(drive get_full_tree | awk -F'\t' \
  '$2 == "NSTextField" && $10 == "Export Movie" && prev == "Save As:" { print $9; exit }
   $2 == "NSTextField" { prev = $3 }')
OUTPUT_FILE=$(drive get "$FIELD")
drive click "$(widget_id NSButton Export "Export Movie")" >/dev/null
drive wait_until --text "Export Complete!" --timeout 120 >/dev/null ||
  fail "export did not complete"
DURATION=$(as_user ffprobe -v error -show_entries format=duration \
  -of default=noprint_wrappers=1:nokey=1 "$OUTPUT_FILE")
awk -v d="$DURATION" 'BEGIN { exit !(d > 5.9 && d < 6.1) }' ||
  fail "exported duration is $DURATION s, not 6"
pass "exported $DURATION s"

echo "All speed checks passed."
