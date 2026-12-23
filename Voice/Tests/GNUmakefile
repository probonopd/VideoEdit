# Tests of the folder above by itself: nothing outside of it is used but
# Foundation and the ffmpeg program. voice-enhance is a command to try it.
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_VoiceEnhanceSettings t_VoiceEnhanceChain t_VoiceEnhancer \
	voice-enhance

VOICE = $(wildcard ../*.m)

t_VoiceEnhanceSettings_OBJC_FILES = t_VoiceEnhanceSettings.m $(VOICE)
t_VoiceEnhanceChain_OBJC_FILES = t_VoiceEnhanceChain.m $(VOICE)
t_VoiceEnhancer_OBJC_FILES = t_VoiceEnhancer.m VoiceTestSound.m $(VOICE)
voice-enhance_OBJC_FILES = voice-enhance.m $(VOICE)

ADDITIONAL_INCLUDE_DIRS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I..

include $(GNUSTEP_MAKEFILES)/test-tool.make
