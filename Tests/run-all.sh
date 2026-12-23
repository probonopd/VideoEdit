#!/bin/bash
# Builds and runs the test tools of all layers and prints one line per tool.
#
#   Tests/run-all.sh [display number] [layer ...]
#
# Starts its own Xvfb on the display (default 77) and stops it at the end.
# Build the application first. Every tool gets JOBS (default 4) neighbours and
# at most 120 seconds, the soak test 400. Logs stay in $LOGS. The exit code is 0 only when every
# tool ran to its end and no check failed.
cd "$(dirname "$0")/.." || exit 2
number=${1:-77}
shift
layers=("$@")
[ ${#layers[@]} -gt 0 ] || layers=(Model Commands Soak Engine Workers Views Controllers)
jobs=${JOBS:-4}
export LOGS=${LOGS:-$(mktemp -d /tmp/ve-tests.XXXXXX)}
mkdir -p "$LOGS"

Xvfb ":$number" -screen 0 1600x1000x24 >"$LOGS/xvfb.log" 2>&1 &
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

run_tool() {
  layer=$1 tool=$2 log=$LOGS/$tool.log
  cd "Tests/$layer" || exit 1
  # The soak test alone needs most of a minute of processor time.
  limit=120
  [ "$layer" = Soak ] && limit=400
  # It makes every edit there is, and each is drawn.
  [ "$tool" = t_Controllers_UndoAudit ] && limit=900
  timeout -s KILL $limit "./obj/$tool" >"$log" 2>&1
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
  (cd "Tests/$layer" && { make -j"$jobs" \
      || { find . -name '*.m.d' -delete; make; }; }) \
    >"$LOGS/build-$layer.log" 2>&1 \
    || echo "FAIL build of Tests/$layer, see $LOGS/build-$layer.log"
  for source in Tests/"$layer"/t_*.m; do
    echo "$layer $(basename "$source" .m)"
  done
done >"$LOGS/list"
grep '^FAIL' "$LOGS/list"
grep -v '^FAIL' "$LOGS/list" \
  | xargs -P "$jobs" -L 1 bash -c 'run_tool "$0" "$1"' | sort -k2 | tee "$LOGS/summary"
echo "logs in $LOGS"
! grep -q '^FAIL' "$LOGS/list" "$LOGS/summary"
