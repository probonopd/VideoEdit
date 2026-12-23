include $(GNUSTEP_MAKEFILES)/common.make
include GNUmakefile.options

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
	$(filter-out $(UPLOAD_WORKERS),$(wildcard Workers/*.m)) \
	$(wildcard Views/*.m) \
	$(wildcard Controllers/*.m) \
	$(filter-out $(UPLOAD_PANELS),$(wildcard Panels/*.m)) \
	$(wildcard Voice/*.m) \
	$(wildcard Agent/*.m) \
	$(SPEECH_SOURCES)

# Uploading to YouTube, unless built with youtube=no.
ifneq ($(youtube),no)
VideoEdit_OBJC_FILES += $(UPLOAD_SOURCES) $(UPLOAD_PANELS) $(UPLOAD_WORKERS)
endif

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

# The recognition of speech runs in programs of its own, which are made from
# the sources in Speech/ThirdParty. That takes a few minutes the first time.
ifneq ($(speech),no)
VideoEdit_RESOURCE_FILES += Speech/SpeechEngine
endif

#
# Translations: <Language>.lproj/Localizable.strings; English also gives
# words to the effect parameter names the code uses as keys.
#
VideoEdit_LANGUAGES =		English German
VideoEdit_LOCALIZED_RESOURCE_FILES =	Localizable.strings
ifneq ($(speech),no)
VideoEdit_LOCALIZED_RESOURCE_FILES += Transcript.strings
endif
ifneq ($(youtube),no)
VideoEdit_LOCALIZED_RESOURCE_FILES += Upload.strings
endif

#
# Debug: uncomment next line to auto-import test video on launch
#
# ADDITIONAL_FLAGS += -DDEBUG_IMPORT

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/application.make

#
# Toolbar icons: SVG sources in Resources/Icons/src, PNGs generated at 32x32.
# The PNGs are not kept in git because converters may embed dates, so every
# rebuild would change them; building therefore needs svgconvert, which is
# part of gershwin-components. Without it the build stops, so that no
# application is made without its icons.
# before-all is the gnustep-make hook that runs ahead of the resource copy.
# Declared after application.make so before-all is not the default target.
#
SVGCONVERT := $(shell command -v svgconvert 2>/dev/null || { test -x /System/Library/Tools/svgconvert && echo /System/Library/Tools/svgconvert; })
REQUIRE_SVGCONVERT = @test -n "$(SVGCONVERT)" || { echo "error: svgconvert not found in PATH or /System/Library/Tools; build and install svgconvert/ from gershwin-components first" >&2; exit 1; }

before-all:: $(ICONS) $(patsubst Resources/Icons/src/%.svg,Resources/Icons/%.png,$(wildcard Resources/Icons/src/*.svg))

Resources/Icons/%.png: Resources/Icons/src/%.svg
	$(REQUIRE_SVGCONVERT)
	$(SVGCONVERT) -background none $< -resize 32x32! $@

Resources/%.png: Resources/%.svg
	$(REQUIRE_SVGCONVERT)
	$(SVGCONVERT) -background none $< -resize 256x256! $@

ifneq ($(speech),no)
before-all::
	$(MAKE) -C Speech/Engine

# Not with every "make clean": nothing in there changes with VideoEdit.
after-distclean::
	$(MAKE) -C Speech/Engine clean
endif

#
# What a build with speech left in the application goes when it is switched
# off; the texts are copied again when it is switched on.
#
ifeq ($(speech),no)
after-all::
	rm -f VideoEdit.app/Resources/*.lproj/Transcript.strings
	rm -rf VideoEdit.app/Resources/SpeechEngine
endif
# A build without the upload must not keep the texts of an earlier one.
ifeq ($(youtube),no)
before-all::
	@rm -f VideoEdit.app/Resources/*.lproj/Upload.strings
endif
