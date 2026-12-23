#!/bin/bash
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Everything a change has to pass, run on this machine: build without
# warnings, all test tools, the end-to-end scripts.
#
#   Tests/check.sh [first display number] [test user]
#
# Uses two displays, the given one (default 77) and the next.
cd "$(dirname "$0")/.." || exit 2
number=${1:-77}
user=${2:-uitest81}
LOGS=${LOGS:-$(mktemp -d /tmp/ve-check.XXXXXX)}
export LOGS
mkdir -p "$LOGS"
result=0

make clean >/dev/null 2>&1
if ! make -j4 >"$LOGS/build.log" 2>&1 && ! make >>"$LOGS/build.log" 2>&1; then
  grep -E 'error:' "$LOGS/build.log"
  echo "FAIL build, see $LOGS/build.log"
  exit 1
fi
# The two lines about the overridden .desktop rule are expected.
if grep -E '\.(m|h):[0-9]+:[0-9]+: warning:' "$LOGS/build.log"; then
  echo "FAIL the build has warnings"
  result=1
fi

# Only where both converters are installed is there anything to compare.
Tests/Icons/compare.sh >"$LOGS/icons.log" 2>&1
case $? in
  0) ;;
  2) echo "note: $(cat "$LOGS/icons.log")";;
  *) cat "$LOGS/icons.log"; result=1;;
esac

(
  for script in Tests/EndToEnd/{e2e,overdraw,speed,record}.sh; do
    [ -f "$script" ] || continue
    "$script" $((number + 1)) "$user" || echo "FAIL $script"
  done
) >"$LOGS/end-to-end.log" 2>&1 &
Tests/run-all.sh "$number" >"$LOGS/tools.log" 2>&1 || result=1
wait
grep '^FAIL' "$LOGS/tools.log" "$LOGS/end-to-end.log" -h
grep -q '^FAIL' "$LOGS/end-to-end.log" && result=1
[ $result -eq 0 ] && echo "all checks passed ($(grep -c '^ok' "$LOGS/tools.log") test tools)"
echo "logs in $LOGS"
exit $result
