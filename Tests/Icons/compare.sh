#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The icons are drawn with svgconvert where it is installed and with
# rsvg-convert elsewhere. This draws every icon with both, the way the
# GNUmakefile does, and fails when a picture differs by more than the
# smoothing of an edge: no pixel may be off by more than a quarter of full
# scale, and the whole picture by no more than 2 % (root mean square).
#
#   Tests/Icons/compare.sh
#
# Needs both converters and ImageMagick's compare; exits with 2 when one is
# missing, because then nothing was compared.
cd "$(dirname "$0")/../.." || exit 2
tools=$(gnustep-config --variable=GNUSTEP_SYSTEM_TOOLS 2>/dev/null)
SVGCONVERT=$(command -v svgconvert || { [ -x "$tools/svgconvert" ] && echo "$tools/svgconvert"; })
for tool in "${SVGCONVERT:-svgconvert}" rsvg-convert compare; do
  command -v "$tool" >/dev/null || { echo "not compared: $tool is not installed"; exit 2; }
done
OUT=$(mktemp -d "${TMPDIR:-/tmp}/ve-icons.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
result=0
count=0
for source in Resources/Icons/src/*.svg Resources/*.svg; do
  name=$(basename "$source" .svg)
  case "$source" in Resources/Icons/*) size=32;; *) size=256;; esac
  "$SVGCONVERT" -background none "$source" -resize "${size}x${size}!" "$OUT/$name-a.png" || exit 1
  rsvg-convert --width $size --height $size --output "$OUT/$name-b.png" "$source" || exit 1
  off=$(compare -metric AE -fuzz 25% "$OUT/$name-a.png" "$OUT/$name-b.png" null: 2>&1)
  rms=$(compare -metric RMSE "$OUT/$name-a.png" "$OUT/$name-b.png" null: 2>&1 \
    | sed 's/.*(\(.*\))/\1/')
  if [ "$off" != 0 ] || ! awk -v r="$rms" 'BEGIN { exit !(r <= 0.02) }'; then
    echo "FAIL $name: $off pixels far off, difference $rms"
    result=1
  fi
  count=$((count + 1))
done
[ $result -ne 0 ] || echo "PASS: $count icons look the same from svgconvert and rsvg-convert"
exit $result
