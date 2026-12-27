#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Shared by the end-to-end tests: sourced with the test's name set in
# TEST_NAME and its arguments (<display number> <test user>) in "$@".
#
# The application runs as the given test user on its own Xvfb display, so
# that nothing touches the desktop or the recovery records, preferences and
# media library of the person running the test. Pick a display and a user
# no other test is using. Needs sudo, Xvfb, xdotool and DriveUI.

set -eu

[ $# -eq 2 ] || { echo "usage: $0 <display number> <test user>" >&2; exit 2; }
N=$1
U=$2
DISPLAY_NAME=":$N"
SCREEN_W=1600
SCREEN_H=1000
APP="$(cd "$(dirname "$0")" && pwd)/../../VideoEdit.app/VideoEdit"
. "$(dirname "$0")/system.sh"

FAILSHOT=/tmp/videoedit-$TEST_NAME-$N-failure.png
APPLOG=/tmp/videoedit-$TEST_NAME-$N-app.log
fail() {
  echo "FAIL: $*" >&2
  # The work directory goes away on exit; keep what explains the failure.
  if [ -n "${APP_PID:-}" ]; then
    drive capture "$FAILSHOT" >/dev/null 2>&1 &&
      echo "screen at the failure: $FAILSHOT" >&2
    as_user cat "$WORK/app.log" > "$APPLOG" 2>/dev/null &&
      echo "application log: $APPLOG" >&2
  fi
  exit 1
}
pass() { echo "PASS: $*"; }

# JACK has places for eight servers, and one that died keeps its place. When
# they are all taken no server starts, so forget them while none is running.
pgrep -x jackd >/dev/null || rm -f /dev/shm/jack-shm-registry 2>/dev/null

for tool in Xvfb xdotool sudo; do
  command -v "$tool" >/dev/null || fail "$tool is not installed"
done
id "$U" >/dev/null 2>&1 || fail "there is no user $U"
[ -x "$DRIVE_UI" ] || fail "$DRIVE_UI is not installed"
[ -d "$DRIVE_UI_BUNDLE" ] || fail "$DRIVE_UI_BUNDLE is not installed"
[ -x "$APP" ] || fail "build the application first ($APP is missing)"
[ ! -e "/tmp/.X11-unix/X$N" ] || fail "display $DISPLAY_NAME is already in use"
if pgrep -u "$U" -x VideoEdit >/dev/null; then
  fail "VideoEdit already runs as $U; that slot is taken"
fi

# The test user must be able to write here and read the fixtures.
WORK=$(sudo -u "$U" mktemp -d "/tmp/videoedit-$TEST_NAME.XXXXXX")
XVFB_PID=
APP_PID=
cleanup() {
  set +e
  [ -n "$APP_PID" ] && sudo -u "$U" kill -9 "$APP_PID" 2>/dev/null
  # The next script takes the same slot.
  for _ in $(seq 50); do
    [ -n "$APP_PID" ] && kill -0 "$APP_PID" 2>/dev/null || break
    sleep 0.1
  done
  [ -n "$XVFB_PID" ] && kill "$XVFB_PID" 2>/dev/null
  # A test that makes a file outside $WORK names it here.
  [ -n "${OUTPUT_FILE:-}" ] && sudo -u "$U" rm -f "$OUTPUT_FILE"
  sudo -u "$U" rm -rf "$WORK"
}
trap cleanup EXIT INT TERM

# With the desktop's font set where there is one, see system.sh.
as_user() {
  sudo -H -u "$U" env DISPLAY="$DISPLAY_NAME" $FONT_ENV "$@"
}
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

# 1 when the button with this title is hidden, 0 when it can be seen.
hidden_flag() {
  drive get_full_tree | awk -F'\t' -v t="$1" \
    '$2 == "NSButton" && $3 == t { print $7; exit }'
}

# Chooses an item of a top level menu by the titles of both; Undo and Redo
# are found with the name of the step after them as well. Their places
# differ: every new command moves the items, and where the menu is not a bar
# GNUstep takes the application's own menu apart, so that File comes first.
# Where the menus are windows of the application and not a bar of the
# desktop, an item learns whether it can be chosen when its menu is opened:
# the menu is opened and closed with the mouse first.
choose_item() {
  top=$(drive get_full_tree | awk -F'\t' -v m="$1" \
    '$2 == "NSMenuItem" && $3 == m && $7 == 0 { print $9; exit }')
  if [ -n "$top" ]; then
    click_widget "$top"; sleep 0.5
    click_widget "$top"; sleep 0.3
  fi
  places=$(drive menu | awk -F'\t' -v m="$1" -v t="$2" \
    '$1 == 0 { top = $3; place = $2 }
     $1 == 1 && top == m && ($3 == t || index($3, t " ") == 1) {
       print place, $2; exit }')
  [ -n "$places" ] || fail "no menu item \"$2\" in \"$1\""
  drive menu_invoke $places >/dev/null
}

# X11 coordinates of the centre of a widget's screen_frame; GNUstep's y
# grows upwards, X11's downwards.
center_of() {
  drive get_full_tree | awk -F'\t' -v id="$1" -v h="$SCREEN_H" '$9 == id {
      gsub(/[{}=;a-z]/, " ", $6); split($6, f, " +");
      printf "%d %d\n", f[2] + f[4] / 2, h - (f[3] + f[5] / 2); exit }'
}

# A real mouse click on the middle of a widget.
click_widget() {
  set -- $(center_of "$1")
  [ $# -eq 2 ] || fail "widget to click not found"
  DISPLAY=$DISPLAY_NAME xdotool mousemove "$1" "$2" mousedown 1 sleep 0.2 mouseup 1
}

# Chooses a file in an open panel by the panel's title, the file's name and
# the word on the button that opens it.
# The desktop's panel lists the files in a table and opens with "Open";
# GNUstep's own has a browser, whose cells are not widgets, and a field for
# the name that it types into, and opens with "OK".
choose_file() {
  i=0
  until kind=$(drive get_full_tree | awk -F'\t' -v w="$1" -v t="$2" '
      $10 == w && $2 == "NSTableViewRow" && $3 == t { row = 1 }
      $10 == w && $2 == "NSTableView" { table = 1 }
      $10 == w && $2 == "NSBrowser" { browser = 1 }
      END { if (row) print "table"; else if (browser && !table) print "browser" }') &&
      [ -n "$kind" ]; do
    i=$((i + 1)); [ $i -lt 40 ] || fail "the panel \"$1\" did not open"
    sleep 0.25
  done
  if [ "$kind" = table ]; then
    click_widget "$(widget_id NSTableViewRow "$2" "$1")"
    sleep 0.5
    # A theme from before 27 December 2026 writes Open on the button, whatever
    # word the application asks for.
    button=$(widget_id NSButton "${3:-Open}" "$1")
    [ -n "$button" ] || button=$(widget_id NSButton Open "$1")
    click_widget "$button"
  else
    name=$(drive get_full_tree | awk -F'\t' -v w="$1" \
      '$10 == w && $2 == "NSForm" { print $9; exit }')
    # The first click into a new panel only makes it the one that is typed
    # into where no window manager does that.
    click_widget "$name"; sleep 0.3; click_widget "$name"; sleep 0.3
    DISPLAY=$DISPLAY_NAME xdotool type --delay 40 "$2"
    sleep 0.3
    click_widget "$(widget_id NSButton OK "$1")"
  fi
}

start_display() {
  Xvfb "$DISPLAY_NAME" -screen 0 "${SCREEN_W}x${SCREEN_H}x24" -nolisten tcp \
    >/dev/null 2>&1 &
  XVFB_PID=$!
  i=0
  until [ -e "/tmp/.X11-unix/X$N" ]; do
    i=$((i + 1)); [ $i -lt 50 ] || fail "Xvfb did not start"; sleep 0.1
  done
}

# Starts the application in $WORK with the given extra arguments and waits
# for its main window. The test user's recovery records are removed first:
# one left by an earlier run that was killed would open the recovery alert
# in front of everything.
launch_app() {
  as_user sh -c '. "$0/GNUstep.sh"; rm -rf "$(gnustep-config \
    --variable=GNUSTEP_USER_LIBRARY)/ApplicationSupport/VideoEdit/Recovery"' \
    "$MAKEFILES"
  # The subshell hides the "Killed" notice of the kill -9 in cleanup.
  # E2E_PRELOAD runs the application against a library build that is not
  # installed (LD_LIBRARY_PATH loses against the application's RUNPATH);
  # the test user must be able to read it. VE_AUDIO_OUTPUT_DEVICE=none
  # keeps an unattended run of this script from opening the machine's
  # real sound card every time playback is exercised.
  # A socket that another test user left behind blocks an application that
  # gets the same process number.
  for socket in /tmp/driveui.*.sock; do
    number=${socket#/tmp/driveui.}; number=${number%.sock}
    # ps and sudo: kill and rm are refused on what another user owns.
    [ ! -S "$socket" ] || ps -p "$number" >/dev/null 2>&1 || sudo rm -f "$socket"
  done
  (as_user env ${E2E_PRELOAD:+LD_PRELOAD=$E2E_PRELOAD} \
    VE_AUDIO_OUTPUT_DEVICE=none ${E2E_ENV:-} sh -c \
    'cd "$1" && . "$0/GNUstep.sh" && app=$2 && bundle=$3 && shift 3 &&
    exec "$app" -NSUseRunningCopy NO -NSLanguages "(English)" \
      -GSAppKitUserBundles "(\"$bundle\")" \
      "$@" > app.log 2>&1' "$MAKEFILES" "$WORK" "$APP" "$DRIVE_UI_BUNDLE" \
    $THEME_ARGUMENTS "$@"; :) 2>/dev/null &
  i=0
  until APP_PID=$(pgrep -n -u "$U" -x VideoEdit) &&
        [ -S "/tmp/driveui.$APP_PID.sock" ]; do
    i=$((i + 1)); [ $i -lt 60 ] || fail "VideoEdit did not start"; sleep 0.5
  done
  drive wait_until --class NSButton --text Play --timeout 30 >/dev/null ||
    fail "main window did not appear"
  pass "application started"
}
