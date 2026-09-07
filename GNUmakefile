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
	$(wildcard Panels/*.m)

#
# Resources: everything under Resources/, except VCS-only files.
#
VideoEdit_RESOURCE_FILES =	$(filter-out %/.gitkeep,$(wildcard Resources/*))

#
# Debug: uncomment next line to auto-import test video on launch
#
# ADDITIONAL_FLAGS += -DDEBUG_IMPORT

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/application.make

-include GNUmakefile.postamble
