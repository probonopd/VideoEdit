#!/bin/bash
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# An isolated desktop with VideoEdit on it, for the pictures of the guide:
# WindowManager, Menu and the application, on a display and as a user of
# their own. Run as root or with sudo; never on a display that is in use.
#
#   session.sh N USER up                     X server, window manager, menu bar
#   session.sh N USER app [argument ...]     starts VideoEdit (again)
#   session.sh N USER quit                   ends VideoEdit
#   session.sh N USER fresh                  forgets the user's settings, films and caches
#   session.sh N USER do COMMAND ...         runs a command there as the user
#   session.sh N USER down
#
# VE_SCREEN (1440x900) is the size of the display.
set -u
[ $# -ge 3 ] || { sed -n '5,17p' "$0"; exit 2; }
N=$1 U=$2 COMMAND=$3
shift 3
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
. "$ROOT/Tests/EndToEnd/system.sh"
HOME_OF=$(getent passwd "$U" | cut -d: -f6)
[ -n "$HOME_OF" ] || { echo "there is no user $U" >&2; exit 2; }
STATE=/tmp/ve-guide-$N
CORE=$SYSTEM_LIBRARY/CoreServices/Applications

as_user() {
  sudo -H -u "$U" env DISPLAY=":$N" VE_AUDIO_OUTPUT_DEVICE=none $FONT_ENV \
    ${VE_ENV:-} DBUS_SESSION_BUS_ADDRESS="$(cat "$STATE/bus" 2>/dev/null)" "$@"
}
launch() {
  local log=$1
  shift
  as_user sh -c '. "$0/GNUstep.sh"; log=$1; shift; exec setsid "$@" >"$log" 2>&1 </dev/null' \
    "$MAKEFILES" "$STATE/$log.log" "$@" &
}
quit_app() {
  # Only the application of this user, which the pattern of its path names.
  pkill -u "$U" -f 'VideoEdit\.app/VideoEdit'
  for _ in $(seq 40); do pgrep -u "$U" -f 'VideoEdit\.app/VideoEdit' >/dev/null || return 0; sleep 0.1; done
  pkill -9 -u "$U" -f 'VideoEdit\.app/VideoEdit'
}

case $COMMAND in
up)
  [ ! -S "/tmp/.X11-unix/X$N" ] || { echo "display $N is in use" >&2; exit 1; }
  mkdir -p "$STATE" && chown "$U" "$STATE"
  setsid Xvfb ":$N" -screen 0 "${VE_SCREEN:-1440x900}x24" -nolisten tcp -ac >/dev/null 2>&1 &
  echo $! >"$STATE/xvfb"
  for _ in $(seq 50); do [ -S "/tmp/.X11-unix/X$N" ] && break; sleep 0.1; done
  as_user dbus-launch --sh-syntax | sed -n "s/^DBUS_SESSION_BUS_ADDRESS='\(.*\)';/\1/p" >"$STATE/bus.new"
  mv "$STATE/bus.new" "$STATE/bus"
  launch wm "$CORE/WindowManager.app/WindowManager"
  launch menu "$CORE/Menu.app/Menu"
  sleep 3
  DISPLAY=:$N xsetroot -solid '#5a7a9a' 2>/dev/null
  echo "up" ;;
app)
  quit_app
  launch app "$ROOT/VideoEdit.app/VideoEdit" -NSUseRunningCopy NO -GSTheme Eau \
    -GSAppKitUserBundles "(\"$DRIVE_UI_BUNDLE\")" "$@"
  for _ in $(seq 60); do
    pid=$(pgrep -u "$U" -f 'VideoEdit\.app/VideoEdit' | tail -n 1)
    [ -n "$pid" ] && [ -S "/tmp/driveui.$pid.sock" ] && { echo "$pid" >"$STATE/pid"; sleep 2; echo "$pid"; exit 0; }
    sleep 0.5
  done
  echo "VideoEdit did not start, see $STATE/app.log" >&2; exit 1 ;;
quit) quit_app ;;
fresh)
  quit_app
  as_user sh -c '. "$0/GNUstep.sh"; library=$(gnustep-config --variable=GNUSTEP_USER_LIBRARY)
    rm -rf "$library/ApplicationSupport/VideoEdit" "$library/Caches/VideoEdit"
    defaults delete VideoEdit >/dev/null 2>&1; true' "$MAKEFILES" ;;
do) as_user "$@" ;;
down)
  pkill -9 -u "$U"
  kill "$(cat "$STATE/xvfb")" 2>/dev/null
  rm -rf "$STATE" ;;
*) echo "unknown command $COMMAND" >&2; exit 2 ;;
esac
