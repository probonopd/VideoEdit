#!/bin/bash
# Builds and runs the test tools of all layers and prints one line per tool.
#
#   Tests/run-all.sh [display number] [layer ...]
#
# Starts its own Xvfb on the display (default 77), and one more for each
# neighbour, and stops them at the end.
# Build the application first. Every tool gets JOBS (default 4) neighbours and
# at most 900 seconds. Logs stay in $LOGS. The exit code is 0 only when every
# tool ran to its end and no check failed. Runs of several checkouts wait for
# each other: one after the other they are done sooner than all at once.
cd "$(dirname "$0")/.." || exit 2
number=${1:-77}
shift
layers=("$@")
[ ${#layers[@]} -gt 0 ] || layers=(Voice Model Commands Soak Engine Workers Views Controllers Agent AgentReading Upload Transcript Speech)
# A build with speech=no has neither.
if grep -q 'define VE_SPEECH 0' VEBuildOptions.h; then
  known=()
  for layer in "${layers[@]}"; do
    case "$layer" in Transcript|Speech) ;; *) known+=("$layer");; esac
  done
  layers=("${known[@]}")
fi
jobs=${JOBS:-4}
export LOGS=${LOGS:-$(mktemp -d /tmp/ve-tests.XXXXXX)}
mkdir -p "$LOGS"
exec 9>/tmp/ve-run-all.lock
flock 9
# JACK has places for eight servers, and one that died keeps its place. When
# they are all taken no server starts, so forget them while none is running.
pgrep -x jackd >/dev/null || rm -f /dev/shm/jack-shm-registry 2>/dev/null

# Runs of several checkouts at the same time must not share files.
export TEMP=$(mktemp -d /tmp/ve-temp.XXXXXX)
servers=()
trap 'kill "${servers[@]}" 2>/dev/null; rm -rf "$TEMP"' EXIT
# A display for each neighbour: on a shared one the window of one tool covers
# what another one is recording or looking at. The first has the number that
# was asked for, the others take any that is free.
export DISPLAYS=
for ((slot = 0; slot < jobs; slot++)); do
  [ $slot -eq 0 ] && chosen=":$number" || chosen=
  : >"$TEMP/display"
  Xvfb $chosen -displayfd 3 -screen 0 1600x1000x24 \
    3>"$TEMP/display" >>"$LOGS/xvfb.log" 2>&1 9>&- &
  servers+=($!)
  for _ in $(seq 100); do
    [ -s "$TEMP/display" ] && break
    sleep 0.1
  done
  [ -s "$TEMP/display" ] || { echo "Xvfb $chosen did not start"; exit 2; }
  DISPLAYS+="$(tr -d '\n' <"$TEMP/display") "
done

# Voice/ and Speech/ can be copied to other applications, so their tests are
# inside them.
folder() {
  case "$1" in Voice|Speech) echo "$1/Tests";; *) echo "Tests/$1";; esac
}
export -f folder

run_tool() {
  layer=$1 tool=$2 log=$LOGS/$tool${3:+.$3}.log
  [ -z "$3" ] || export LANG=$3
  displays=($DISPLAYS)
  export DISPLAY=":${displays[$SLOT]}"
  cd "$(folder "$layer")" || exit 1
  # Long enough for the exports and the audit of every edit on a machine
  # that has other work; only what hangs comes to its end here.
  limit=900
  timeout -s KILL $limit "./obj/$tool" >"$log" 2>&1 9>&-
  code=$?
  passed=$(grep -c '^Passed test' "$log")
  failed=$(grep -c '^Failed test' "$log")
  state=ok
  [ $code -eq 0 ] && [ "$failed" -eq 0 ] && [ "$passed" -gt 0 ] || state=FAIL
  printf '%-4s %-44s passed %4d failed %3d exit %d\n' \
    $state "$tool${3:+ $3}" "$passed" "$failed" $code
}
export -f run_tool

for layer in "${layers[@]}"; do
  # The tools of a layer share object files, so a parallel build can leave a
  # truncated dependency file behind. Those go before the serial second try.
  (cd "$(folder "$layer")" && { make -j"$jobs" \
      || { find . -name '*.m.d' -delete; make; }; }) \
    >"$LOGS/build-$layer.log" 2>&1 \
    || echo "FAIL build of $layer, see $LOGS/build-$layer.log"
  for source in "$(folder "$layer")"/t_*.m "$(folder "$layer")"/t_*.mm; do
    [ -e "$source" ] || continue
    # A build with youtube=no has no tools of the upload and the stream.
    case "$source" in *Upload*|*t_Controllers_Live*)
      grep -q 'define VE_UPLOAD 0' VEBuildOptions.h && continue;;
    esac
    name=$(basename "$source")
    echo "$layer ${name%%.*}"
  done
done >"$LOGS/list"
# Where 1.5 is written 1,5 exports lost their sound. German number rules are
# tried where the machine has them: "localedef -i de_DE -f UTF-8 de_DE.UTF-8".
german=$(locale -a 2>/dev/null | grep -iE '^de_DE\.utf-?8$' | head -n 1)
if [ -n "$german" ]; then
  grep -E ' t_Engine_(SoundMix|MediaSet|ExportFilm|ExportTask)$' "$LOGS/list" \
    | sed "s/$/ $german/" >>"$LOGS/list"
else
  echo "note: no German locale, its number rules are not tried"
fi
grep '^FAIL' "$LOGS/list"
# The longest go first, so that none of them is left over at the end.
long='t_Controllers_UndoAudit$|t_Engine_MediaSet|t_Controllers_ExportRun$|t_Soak_Editing$'
{ grep -E "$long" "$LOGS/list"; grep -vE "^FAIL|$long" "$LOGS/list"; } \
  | xargs --process-slot-var=SLOT -P "$jobs" -L 1 bash -c 'run_tool "$0" "$1" "$2"' | sort -k2 | tee "$LOGS/summary"
echo "logs in $LOGS"
! grep -q '^FAIL' "$LOGS/list" "$LOGS/summary"
