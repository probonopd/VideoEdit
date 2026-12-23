# Tests of the folder above by itself: nothing outside of it is used but
# Foundation, libcurl and the ffmpeg program. speech-write is a command to
# try it: it writes down what is said in a file.
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_SpeechLines t_SpeechStretches t_SpeechModels \
	t_SpeechRecognizer t_SpeechReal speech-write

SPEECH = $(wildcard ../*.m)

SUPPORT = SpeechTestSupport.m $(SPEECH)

t_SpeechLines_OBJC_FILES = t_SpeechLines.m $(SUPPORT)
t_SpeechStretches_OBJCC_FILES = t_SpeechStretches.mm
t_SpeechStretches_OBJC_FILES = $(SUPPORT)
t_SpeechModels_OBJC_FILES = t_SpeechModels.m $(SUPPORT)
t_SpeechRecognizer_OBJC_FILES = t_SpeechRecognizer.m $(SUPPORT)
t_SpeechReal_OBJC_FILES = t_SpeechReal.m $(SUPPORT)
speech-write_OBJC_FILES = speech-write.m $(SPEECH)

ADDITIONAL_INCLUDE_DIRS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I..
ADDITIONAL_CPPFLAGS += $(shell pkg-config --cflags libcurl)
ADDITIONAL_TOOL_LIBS += $(shell pkg-config --libs libcurl)

include $(GNUSTEP_MAKEFILES)/test-tool.make

before-all::
	$(MAKE) -C ../Engine
