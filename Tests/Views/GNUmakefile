# View-layer tests (one tool per concern)
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Views_TimelineSnapping t_Views_TimelineLayout

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework

t_Views_TimelineSnapping_OBJC_FILES = t_Views_TimelineSnapping.m
t_Views_TimelineLayout_OBJC_FILES = t_Views_TimelineLayout.m

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make
