# Tests of the folder above by itself: nothing outside of it is used but
# Foundation, libcurl and the ffmpeg program. speech-write is a command to
# try it: it writes down what is said in a file.
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = speech-write

SPEECH = $(wildcard ../*.m)

speech-write_OBJC_FILES = speech-write.m $(SPEECH)

ADDITIONAL_INCLUDE_DIRS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I..
ADDITIONAL_CPPFLAGS += $(shell pkg-config --cflags libcurl)
ADDITIONAL_TOOL_LIBS += $(shell pkg-config --libs libcurl)

include $(GNUSTEP_MAKEFILES)/test-tool.make

before-all::
	$(MAKE) -C ../Engine
