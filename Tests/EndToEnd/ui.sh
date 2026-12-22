#!/bin/bash
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Drives VideoEdit by hand on its own Xvfb display, as its own test user.
#
#   ui.sh 81 uitest81 start [app argument ...]   with a small sample film
#   ui.sh 81 uitest81 shot out.png               screenshot
#   ui.sh 81 uitest81 menu Edit/Undo             opens the menus with the mouse
#   ui.sh 81 uitest81 click X Y [button]         real click, screen pixels
#   ui.sh 81 uitest81 key ctrl+z                 real key
#   ui.sh 81 uitest81 drag X1 Y1 X2 Y2
#   ui.sh 81 uitest81 drive get_full_tree        any drive_ui command
#   ui.sh 81 uitest81 log                        what the application printed
#   ui.sh 81 uitest81 stop
#
# The sample film has two clips of 4 s and 6 s with sound, a third one in
# the library only, and music. Pass -NSLanguages '(German)' or
# -GSScaleFactor 1.1 to start; VE_EMPTY=1 starts without the film, VE_ENV adds
# environment variables (VE_ENV=NSZombieEnabled=YES).
set -u
[ $# -ge 3 ] || { sed -n '7,22p' "$0"; exit 2; }
N=$1 U=$2 COMMAND=$3
shift 3
APP="$(cd "$(dirname "$0")" && pwd)/../../VideoEdit.app/VideoEdit"
STATE=/tmp/ve-ui-$N
MAKEFILES=$(gnustep-config --variable=GNUSTEP_MAKEFILES)
export DISPLAY=:$N
as_user() {
  sudo -H -u "$U" env DISPLAY=":$N" VE_AUDIO_OUTPUT_DEVICE=none ${VE_ENV:-} \
    FONTCONFIG_PATH=/System/Library/Preferences \
    FONTCONFIG_FILE=/System/Library/Preferences/fonts.conf "$@"
}
drive() { as_user /System/Library/Tools/drive_ui --pid "$(cat "$STATE/pid")" "$@"; }

make_film() {
  as_user ffmpeg -y -v error -f lavfi -i testsrc=s=640x360:r=25:d=4 \
    -f lavfi -i sine=f=440:d=4 -af volume=6 -c:v libx264 -pix_fmt yuv420p "$1/beach.mp4"
  as_user ffmpeg -y -v error -f lavfi -i testsrc2=s=640x360:r=25:d=6 \
    -f lavfi -i sine=f=660:d=6 -af volume=6 -c:v libx264 -pix_fmt yuv420p "$1/dog.mp4"
  as_user ffmpeg -y -v error -f lavfi -i smptebars=s=640x360:r=25:d=5 \
    -f lavfi -i sine=f=550:d=5 -af volume=6 -c:v libx264 -pix_fmt yuv420p "$1/garden.mp4"
  as_user ffmpeg -y -v error -f lavfi -i sine=f=220:d=20 -af volume=6 "$1/music.wav"
  as_user python3 - "$1" <<'P'
import plistlib, sys
d = sys.argv[1]
def asset(n, kind, length, w=640, h=360):
    return {'unique-id': n, 'name': n, 'file-path': d + '/' + n, 'media-type': kind,
            'duration-seconds': float(length), 'width': w, 'height': h,
            'frames-per-second': 25.0, 'has-audio': True,
            'audio-sample-rate': 44100, 'audio-channels': 1}
def clip(n, start, length):
    return {'unique-id': 'clip-' + n, 'asset-id': n, 'timeline-start': float(start),
            'source-in': 0.0, 'source-out': float(length), 'speed': 1.0,
            'volume': 1.0, 'muted': False, 'opacity': 1.0}
def track(name, kind, media, i, clips):
    return {'uniqueID': name, 'kind': kind, 'mediaType': media, 'trackIndex': i,
            'muted': False, 'soloed': False, 'gain': 1.0, 'pan': 0.0, 'height': 48.0,
            'clips': clips}
plistlib.dump({'project-version': 2, 'settings': {'width': 640, 'height': 360, 'fps': 25.0,
                                       'defaultImageDuration': 5.0},
  'metadata': {}, 'subtitles': [],
  'assets': [asset('beach.mp4', 0, 4), asset('dog.mp4', 0, 6), asset('garden.mp4', 0, 5),
             asset('music.wav', 1, 20, 0, 0)],
  'timeline': {'markers': [], 'tracks': [
    track('v2', 0, 0, 0, []),
    track('v1', 1, 0, 1, [clip('beach.mp4', 0, 4), clip('dog.mp4', 4, 6)]),
    track('a1', 2, 1, 2, [clip('music.wav', 0, 10)]),
    track('t1', 3, 0, 3, [])]}}, open(d + '/film.veproject', 'wb'))
P
}

case $COMMAND in
start)
  [ -S "/tmp/.X11-unix/X$N" ] && { echo "display $N is in use"; exit 1; }
  [ -e "$STATE" ] && { echo "already started, stop it first"; exit 1; }
  as_user mkdir -p "$STATE"
  as_user sh -c '. "$0/GNUstep.sh"; rm -rf "$(gnustep-config \
    --variable=GNUSTEP_USER_LIBRARY)/ApplicationSupport/VideoEdit/Recovery"' "$MAKEFILES"
  if [ -z "${VE_EMPTY:-}" ]; then
    make_film "$STATE" || exit 1
    set -- -GSFilePath "$STATE/film.veproject" "$@"
  fi
  setsid Xvfb ":$N" -screen 0 "${VE_SCREEN:-1600x1000}x24" -nolisten tcp >/dev/null 2>&1 &
  echo $! >"/tmp/ve-ui-$N.xvfb"
  for _ in $(seq 50); do [ -S "/tmp/.X11-unix/X$N" ] && break; sleep 0.1; done
  (as_user sh -c 'cd "$1" && . "$0/GNUstep.sh" && app=$2 && shift 2 && echo $$ > pid &&
     exec setsid "$app" -NSUseRunningCopy NO -GSTheme Eau \
       -GSAppKitUserBundles "(\"/System/Library/Bundles/DriveUI.bundle\")" \
       "$@" > app.log 2>&1 < /dev/null' "$MAKEFILES" "$STATE" "$APP" "$@" &) >/dev/null 2>&1
  for _ in $(seq 60); do
    [ -s "$STATE/pid" ] && [ -S "/tmp/driveui.$(cat "$STATE/pid").sock" ] \
      && drive get_full_tree 2>/dev/null | grep -q VETimelineView && { sleep 1; echo started; exit 0; }
    sleep 0.5
  done
  echo "did not start, see $STATE/app.log"; exit 1 ;;
stop)
  as_user kill -9 "$(cat "$STATE/pid")" 2>/dev/null
  kill "$(cat "/tmp/ve-ui-$N.xvfb")" 2>/dev/null
  for _ in $(seq 50); do [ -S "/tmp/.X11-unix/X$N" ] || break; sleep 0.1; done
  as_user rm -rf "$STATE"; rm -f "/tmp/ve-ui-$N.xvfb" ;;
shot) import -window root "$1" ;;
menu) drive menu_select "$1" ;;
click) xdotool mousemove "$1" "$2" sleep 0.1 mousedown "${3:-1}" sleep 0.15 mouseup "${3:-1}" sleep 0.3 ;;
drag) xdotool mousemove "$1" "$2" mousedown 1 sleep 0.2 mousemove "$((($1 + $3) / 2))" "$((($2 + $4) / 2))" \
        sleep 0.2 mousemove "$3" "$4" sleep 0.3 mouseup 1 sleep 0.3 ;;
key) xdotool key "$@"; sleep 0.3 ;;
type) xdotool type --delay 40 "$1"; sleep 0.3 ;;
drive) drive "$@" ;;
log) cat "$STATE/app.log" ;;
*) echo "unknown command $COMMAND"; exit 2 ;;
esac
