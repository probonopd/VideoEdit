#!/bin/bash
# Generates a .desktop file from a GNUstep Info-gnustep.plist
# Called by GNUmakefile.postamble to bypass broken pl2link.
PLIST="$1"
DESKTOP="$2"

if [ -z "$DESKTOP" ] || [ -z "$PLIST" ] || [ ! -f "$PLIST" ]; then
    echo "Usage: $0 <plist> <desktop>" >&2
    exit 1
fi

NAME=$(awk -F'"' '/NSExecutable/{print $2}' "$PLIST")
EXECPATH="/System/Library/Tools//openapp $NAME"

cat > "$DESKTOP" << EOF
[Desktop Entry]
Type=Application
Categories=X-GNUstep;
Name=$NAME
StartupWMClass=$NAME
Comment=GNUstep Application
Icon=/System/Applications/$NAME.app/Resources/$NAME.png
Exec=$EXECPATH
EOF
chmod a+x "$DESKTOP"
