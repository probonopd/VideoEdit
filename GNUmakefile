include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN =	SYSTEM

APP_NAME =			VideoEdit
PACKAGE_NAME =			VideoEdit
VideoEdit_PRINCIPAL_CLASS =	NSApplication

#
# Source: wildcard-compiled so later agents can add files to any layer
# without touching this makefile.
#
VideoEdit_OBJC_FILES =		main.m \
	$(wildcard Model/*.m) \
	$(wildcard Commands/*.m) \
	$(wildcard Engine/*.m) \
	$(wildcard Workers/*.m) \
	$(wildcard Views/*.m) \
	$(wildcard Controllers/*.m) \
	$(wildcard Panels/*.m) \
	$(wildcard Voice/*.m) \
	$(wildcard Agent/*.m)

#
# The application and document icons are drawn in Resources/*.svg; the
# PNGs are made from them below and may not be there yet.
#
ICONS =				Resources/VideoEdit.png \
	Resources/VideoEditProject.png
VideoEdit_APPLICATION_ICON =	VideoEdit.png

#
# Resources: everything under Resources/, except VCS-only files.
#
VideoEdit_RESOURCE_FILES =	$(sort $(ICONS) LICENSE Voice/VoiceModel \
	Agent/videoeditctl Agent/videoedit-mcp \
	$(filter-out %/.gitkeep %.svg,$(wildcard Resources/*)))

#
# Translations: <Language>.lproj/Localizable.strings; English also gives
# words to the effect parameter names the code uses as keys.
#
VideoEdit_LANGUAGES =		English German
VideoEdit_LOCALIZED_RESOURCE_FILES =	Localizable.strings

#
# Debug: uncomment next line to auto-import test video on launch
#
# ADDITIONAL_FLAGS += -DDEBUG_IMPORT

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/application.make

#
# Toolbar icons: SVG sources in Resources/Icons/src, PNGs generated at 32x32.
# The PNGs are not kept in git because ImageMagick embeds dates, so every
# rebuild would change them; building therefore needs convert.
# before-all is the gnustep-make hook that runs ahead of the resource copy.
# Declared after application.make so before-all is not the default target.
#
before-all:: $(ICONS) $(patsubst Resources/Icons/src/%.svg,Resources/Icons/%.png,$(wildcard Resources/Icons/src/*.svg))

Resources/Icons/%.png: Resources/Icons/src/%.svg
	convert -background none -define png:color-type=6 $< -resize 32x32! $@

Resources/%.png: Resources/%.svg
	rsvg-convert -w 256 -h 256 $< -o $@
