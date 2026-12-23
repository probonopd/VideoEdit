#!/bin/bash
# Builds and runs the test tools of all layers and prints one line per tool.
#
#   Tests/run-all.sh [display number] [layer ...]
#
# Starts its own Xvfb on the display (default 77) and stops it at the end.
# Build the application first. Every tool gets JOBS (default 4) neighbours and
# at most 400 seconds. Logs stay in $LOGS. The exit code is 0 only when every
# tool ran to its end and no check failed. Runs of several checkouts wait for
# each other: one after the other they are done sooner than all at once.
cd "$(dirname "$0")/.." || exit 2
number=${1:-77}
shift
layers=("$@")
[ ${#layers[@]} -gt 0 ] || layers=(Voice Model Commands Soak Engine Workers Views Controllers)
jobs=${JOBS:-4}
export LOGS=${LOGS:-$(mktemp -d /tmp/ve-tests.XXXXXX)}
mkdir -p "$LOGS"
exec 9>/tmp/ve-run-all.lock
flock 9

Xvfb ":$number" -screen 0 1600x1000x24 >"$LOGS/xvfb.log" 2>&1 9>&- &
server=$!
# Runs of several checkouts at the same time must not share files.
export TEMP=$(mktemp -d /tmp/ve-temp.XXXXXX)
trap 'kill $server 2>/dev/null; rm -rf "$TEMP"' EXIT
export DISPLAY=":$number"
for _ in $(seq 50); do
  [ -S "/tmp/.X11-unix/X$number" ] && break
  sleep 0.1
done
kill -0 $server 2>/dev/null || { echo "Xvfb :$number did not start"; exit 2; }

# Voice/ can be copied to other applications, so its tests are inside it.
folder() { [ "$1" = Voice ] && echo Voice/Tests || echo "Tests/$1"; }
export -f folder

run_tool() {
  layer=$1 tool=$2 log=$LOGS/$tool.log
  cd "$(folder "$layer")" || exit 1
  # Long enough for the exports and the audit of every edit on a machine
  # that has other work; only what hangs comes to its end here.
  limit=400
  timeout -s KILL $limit "./obj/$tool" >"$log" 2>&1 9>&-
  code=$?
  passed=$(grep -c '^Passed test' "$log")
  failed=$(grep -c '^Failed test' "$log")
  state=ok
  [ $code -eq 0 ] && [ "$failed" -eq 0 ] && [ "$passed" -gt 0 ] || state=FAIL
  printf '%-4s %-44s passed %4d failed %3d exit %d\n' \
    $state "$tool" "$passed" "$failed" $code
}
export -f run_tool

for layer in "${layers[@]}"; do
  # The tools of a layer share object files, so a parallel build can leave a
  # truncated dependency file behind. Those go before the serial second try.
  (cd "$(folder "$layer")" && { make -j"$jobs" \
      || { find . -name '*.m.d' -delete; make; }; }) \
    >"$LOGS/build-$layer.log" 2>&1 \
    || echo "FAIL build of $layer, see $LOGS/build-$layer.log"
  for source in "$(folder "$layer")"/t_*.m; do
    echo "$layer $(basename "$source" .m)"
  done
done >"$LOGS/list"
grep '^FAIL' "$LOGS/list"
# The longest go first, so that none of them is left over at the end.
long='t_Controllers_UndoAudit$|t_Controllers_ExportRun$|t_Soak_Editing$'
{ grep -E "$long" "$LOGS/list"; grep -vE "^FAIL|$long" "$LOGS/list"; } \
  | xargs -P "$jobs" -L 1 bash -c 'run_tool "$0" "$1"' | sort -k2 | tee "$LOGS/summary"
echo "logs in $LOGS"
! grep -q '^FAIL' "$LOGS/list" "$LOGS/summary"
