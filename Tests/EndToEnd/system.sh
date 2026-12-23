#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Where this system keeps what the end-to-end scripts need, asked from
# gnustep-make instead of written out, so that they run on any GNUstep
# system. Sourced by common.sh and ui.sh.
#
#   DRIVE_UI, DRIVE_UI_BUNDLE   DriveUI of gershwin-developer; set them for
#                               one that is not installed
#   E2E_THEME                   the theme to start with; unset it is Eau
#                               where that is installed, otherwise the
#                               user's own (GNUstep's, for a new test user);
#                               empty for the user's own in any case

SYSTEM_LIBRARY=$(gnustep-config --variable=GNUSTEP_SYSTEM_LIBRARY)
SYSTEM_TOOLS=$(gnustep-config --variable=GNUSTEP_SYSTEM_TOOLS)
[ -n "$SYSTEM_LIBRARY" ] && [ -n "$SYSTEM_TOOLS" ] ||
  { echo "gnustep-config does not answer; load GNUstep.sh first" >&2; exit 2; }
MAKEFILES=$(gnustep-config --variable=GNUSTEP_MAKEFILES)
DRIVE_UI=${DRIVE_UI:-$SYSTEM_TOOLS/drive_ui}
DRIVE_UI_BUNDLE=${DRIVE_UI_BUNDLE:-$SYSTEM_LIBRARY/Bundles/DriveUI.bundle}

# The desktop's font set, where there is a desktop: without it every text
# goes through font substitution and looks and measures different from what
# its users see. Elsewhere the fonts are those of the system.
FONT_ENV=
if [ -f "$SYSTEM_LIBRARY/Preferences/fonts.conf" ]; then
  FONT_ENV="FONTCONFIG_PATH=$SYSTEM_LIBRARY/Preferences
FONTCONFIG_FILE=$SYSTEM_LIBRARY/Preferences/fonts.conf"
fi

if [ -z "${E2E_THEME+set}" ]; then
  E2E_THEME=
  [ ! -d "$SYSTEM_LIBRARY/Themes/Eau.theme" ] || E2E_THEME=Eau
fi
# Passed on to the application as they are. With GNUstep's own theme the
# title bars are left to a window manager, and the test display has none: no
# window is then the main one and a menu command finds no project. So there
# GNUstep is told to see to its windows itself.
THEME_ARGUMENTS=${E2E_THEME:+-GSTheme $E2E_THEME}
[ "$E2E_THEME" = Eau ] ||
  THEME_ARGUMENTS="$THEME_ARGUMENTS -GSBackHandlesWindowDecorations NO"
