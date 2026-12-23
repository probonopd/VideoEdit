# Tests of the upload layer: Foundation and libcurl, against standin.py on
# 127.0.0.1. Nothing here ever talks to the real service.
include $(GNUSTEP_MAKEFILES)/common.make
APP_ROOT = ../..
include $(APP_ROOT)/GNUmakefile.options

TEST_TOOL_NAME = t_Upload_Rules t_Upload_SignIn t_Upload_Transfer \
	t_Upload_Texts t_Upload_Live

# Nothing of it in a build with youtube=no, which may have no libcurl.
ifeq ($(youtube),no)
TEST_TOOL_NAME =
endif

UPLOAD_LAYER = $(wildcard ../../Upload/*.m)
HELPERS = VEUploadTestServer.m ../../Model/NSTask+VELaunch.m

t_Upload_Rules_OBJC_FILES = t_Upload_Rules.m $(UPLOAD_LAYER) $(HELPERS)
t_Upload_SignIn_OBJC_FILES = t_Upload_SignIn.m $(UPLOAD_LAYER) $(HELPERS)
t_Upload_Transfer_OBJC_FILES = t_Upload_Transfer.m $(UPLOAD_LAYER) $(HELPERS)
t_Upload_Texts_OBJC_FILES = t_Upload_Texts.m $(UPLOAD_LAYER) $(HELPERS)
t_Upload_Live_OBJC_FILES = t_Upload_Live.m $(UPLOAD_LAYER) $(HELPERS)

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/test-tool.make
