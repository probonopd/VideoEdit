#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# End-to-end test of speech in a recording: records the test display while a
# voice is played into the microphone of a sound server of its own, stops the
# recording and waits until the words are in the transcript by themselves.
#
# Usage: Tests/EndToEnd/speech.sh <display number> <test user> \
#          <model file> <sound file> <word> ...
#
# The model is one that VideoEdit offers (ggml-tiny-q8_0.bin or larger), the
# words are some that are spoken in the first 10 seconds of the sound. Not
# part of check.sh, which needs no model. SHOT=file.png keeps a picture. Also needs melt, jackd and xterm; no
# real microphone is opened.

[ $# -ge 5 ] || { sed -n '7,19p' "$0"; exit 2; }
MODEL=$3 VOICE_FILE=$4
TEST_NAME=speech
WORDS=$(shift 4; echo "$*")
set -- "$1" "$2"
. "$(dirname "$0")/common.sh"

HOME_DIR=$(getent passwd "$U" | cut -d: -f6)
FOLDER="$HOME_DIR/Videos/VideoEdit Recordings"
MODELS="$HOME_DIR/Library/ApplicationSupport/VideoEdit/Speech Models"
MARK=$WORK/begin
as_user touch "$MARK"
finish() {
  set +e
  [ -n "${SOUND_PID:-}" ] && sudo -u "$U" kill "$SOUND_PID" 2>/dev/null
  [ -n "${PLACED:-}" ] && as_user rm -f "$PLACED"
  sudo -u "$U" find "$FOLDER" -type f -newer "$MARK" -delete 2>/dev/null
  sudo -u "$U" pkill -f "melt -silent $WORK/voice.wav" 2>/dev/null
  cleanup
}
trap finish EXIT INT TERM

NAME=$(basename "$MODEL" .bin); NAME=${NAME#ggml-}
as_user mkdir -p "$MODELS"
if ! as_user test -e "$MODELS/ggml-$NAME.bin"; then
  PLACED="$MODELS/ggml-$NAME.bin"
  as_user tee "$PLACED" <"$MODEL" >/dev/null
fi
as_user tee "$WORK/voice" <"$VOICE_FILE" >/dev/null
as_user ffmpeg -v error -t 11 -i "$WORK/voice" -af loudnorm=I=-20 -ar 48000 \
  "$WORK/voice.wav"

start_display
JACK=JACK_DEFAULT_SERVER=ve-speech-$1
(as_user jackd --no-realtime -n "ve-speech-$1" -d dummy -r 48000 -p 1024 \
  >/dev/null 2>&1; :) &
i=0
until as_user env "$JACK" JACK_NO_START_SERVER=1 jack_lsp >/dev/null 2>&1; do
  i=$((i + 1)); [ $i -lt 50 ] || fail "jackd did not start"; sleep 0.1
done
SOUND_PID=$(pgrep -n -u "$U" -x jackd)
as_user xterm -bg white -fg black -b 0 -geometry 266x76+0+0 -e cat &
sleep 1

E2E_ENV="$JACK" \
launch_app -VECaptureSource "screen Entire Screen" \
  -VECaptureMicrophone microphone -VECaptureComputerSound NO \
  -VECaptureCountdown 0 -VECaptureFramesPerSecond 15 \
  -VECaptureStopShortcut control+command+Escape \
  -VESpeechModel "$NAME"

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

# Somebody speaks: what melt plays goes where the microphone would be.
ports() { as_user env "$JACK" JACK_NO_START_SERVER=1 jack_lsp "$@"; }
i=0
until INPUT=$(ports | grep -i 'microphone.*input'); do
  i=$((i + 1)); [ $i -lt 50 ] || fail "VideoEdit does not listen"; sleep 0.1
done
# melt can crash while it joins the server; then it begins again.
(until as_user env "$JACK" JACK_NO_START_SERVER=1 melt -silent \
    "$WORK/voice.wav" out=275 -consumer jack >/dev/null 2>&1; do
  [ -d "$WORK" ] || break; sleep 0.2
done; :) &
i=0
until ports | grep -q '^mlt.*out_1'; do
  i=$((i + 1)); [ $i -lt 100 ] || fail "the voice does not play"; sleep 0.1
done
SPEAKS=$(ports | grep '^mlt.*out_1' | head -1)
for port in $INPUT; do
  i=0
  until ports -c "$port" | grep -qF "$SPEAKS"; do
    as_user env "$JACK" JACK_NO_START_SERVER=1 jack_connect "$SPEAKS" "$port" \
      >/dev/null 2>&1 || :
    i=$((i + 1)); [ $i -lt 30 ] || fail "the voice does not reach VideoEdit"
    sleep 0.1
  done
done
sleep 12
DISPLAY=$DISPLAY_NAME xdotool key ctrl+alt+Escape
pass "recorded"

# Nobody asks for it: the words come by themselves.
i=0
until as_user find "$HOME_DIR/Library/ApplicationSupport/VideoEdit/Speech" \
    -type f -newer "$MARK" -size +0 2>/dev/null | grep -q .; do
  i=$((i + 1)); [ $i -lt 120 ] || fail "nothing was recognized"; sleep 0.5
done
FOUND=
i=0
until [ -n "$FOUND" ]; do
  FOUND=yes
  for word in $WORDS; do
    as_user find "$HOME_DIR/Library/ApplicationSupport/VideoEdit/Speech" \
      -type f -newer "$MARK" -exec grep -qi "$word" {} + || FOUND=
  done
  i=$((i + 1)); [ $i -lt 120 ] || fail "not all of these were recognized: $WORDS"
  [ -n "$FOUND" ] || sleep 0.5
done
pass "the words are there by themselves: $WORDS"
TAB=$(drive get_full_tree | awk -F'\t' \
  '$2 == "NSButton" && $3 == "Transcript" { print $9; exit }')
click_widget "$TAB"
sleep 1.5
[ -z "${SHOT:-}" ] || import -display $DISPLAY_NAME -window root "$SHOT"
echo "All speech checks passed."
