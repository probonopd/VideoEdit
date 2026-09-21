#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Checks that the main window paints every pixel only once, at a
# fractional scale factor (GSScaleFactor 1.1). A view that is painted again
# without what lies below it being painted first puts its text and icons
# over themselves, and they come out bold. The window is captured after it
# has settled, then again after the application has redisplayed its views
# a few times without changing anything (Edit > Deselect All rebuilds the
# inspector and revalidates the toolbar); both must be the same.
#
# Usage: Tests/EndToEnd/overdraw.sh <display number> <test user> [scale]
#   e.g. Tests/EndToEnd/overdraw.sh 77 uitest87
#
# Also needs ImageMagick (import, convert, compare); see common.sh.

TEST_NAME=overdraw
SCALE=${3:-1.1}
[ $# -ge 2 ] && set -- "$1" "$2"
. "$(dirname "$0")/common.sh"

for tool in import convert compare; do
  command -v "$tool" >/dev/null || fail "$tool is not installed"
done

SHOTS=$(mktemp -d)
trap 'cleanup; rm -rf "$SHOTS"' EXIT INT TERM

start_display
launch_app -GSScaleFactor "$SCALE"
sleep 3

WIN=$(DISPLAY=$DISPLAY_NAME xdotool search --name '^Untitled-1$' | head -1)
[ -n "$WIN" ] || fail "main window not found"
GEOMETRY=$(DISPLAY=$DISPLAY_NAME xwininfo -id "$WIN" | awk '
  /Absolute upper-left X/ { x = $NF } /Absolute upper-left Y/ { y = $NF }
  /Width:/ { w = $NF } /Height:/ { h = $NF }
  END { printf "%dx%d+%d+%d\n", w, h, x, y }')

# Pixels that differ between two captures of the main window, in patches
# of at least 2x2 pixels: text and icons painted over themselves change
# whole strokes, while a view edge that ends inside a device pixel changes
# a one pixel line that is blended again on every redisplay. That seam is
# a separate, far less visible defect and does not count here.
changed_pixels() {
  convert "$SHOTS/$1.png" "$SHOTS/$2.png" -compose difference -composite \
    -colorspace gray -threshold 2% -morphology Open Rectangle:2x2 \
    "$SHOTS/$1-$2.png"
  convert "$SHOTS/$1-$2.png" -format '%[fx:int(mean * w * h + 0.5)]' info:
}

capture() {
  DISPLAY=$DISPLAY_NAME import -window root -crop "$GEOMETRY" +repage \
    "$SHOTS/$1.png"
}

redisplay_unchanged() {
  for i in 1 2 3 4 5; do
    drive menu_invoke 2 12 >/dev/null
    sleep 0.5
  done
  sleep 2
}

capture settled
redisplay_unchanged
capture redisplayed
BAD=$(changed_pixels settled redisplayed)
echo "window ${GEOMETRY}, scale $SCALE: $BAD pixels changed by redisplaying"
if [ "$BAD" -gt 0 ]; then
  cp "$SHOTS/settled.png" "/tmp/videoedit-overdraw-$N-settled.png"
  cp "$SHOTS/redisplayed.png" "/tmp/videoedit-overdraw-$N-redisplayed.png"
  cp "$SHOTS/settled-redisplayed.png" "/tmp/videoedit-overdraw-$N-diff.png"
  fail "the window was painted over itself; see /tmp/videoedit-overdraw-$N-*.png"
fi
pass "no pixel painted over itself at scale $SCALE"
