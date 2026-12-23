# View-layer tests (one tool per concern)
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Views_TimelineSnapping t_Views_TimelineLayout \
	t_Views_TimelineSelection t_Views_Markers \
	t_Views_TrackHeaders t_Views_Keyboard t_Views_Waveform \
	t_Views_MediaBrowserKeys t_Views_ClipPicture t_Views_Contrast t_Views_FractionalViewport \
	t_Views_LargeTimeline t_Views_TimelineDragging t_Views_ZoomToFit

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework

t_Views_TimelineSnapping_OBJC_FILES = t_Views_TimelineSnapping.m
t_Views_TimelineLayout_OBJC_FILES = t_Views_TimelineLayout.m
t_Views_TimelineSelection_OBJC_FILES = t_Views_TimelineSelection.m
t_Views_Markers_OBJC_FILES = t_Views_Markers.m
t_Views_TrackHeaders_OBJC_FILES = t_Views_TrackHeaders.m
t_Views_Keyboard_OBJC_FILES = t_Views_Keyboard.m
t_Views_Waveform_OBJC_FILES = t_Views_Waveform.m
t_Views_MediaBrowserKeys_OBJC_FILES = t_Views_MediaBrowserKeys.m
t_Views_Contrast_OBJC_FILES = t_Views_Contrast.m
t_Views_ClipPicture_OBJC_FILES = t_Views_ClipPicture.m
t_Views_FractionalViewport_OBJC_FILES = t_Views_FractionalViewport.m
t_Views_LargeTimeline_OBJC_FILES = t_Views_LargeTimeline.m
t_Views_ZoomToFit_OBJC_FILES = t_Views_ZoomToFit.m
t_Views_TimelineDragging_OBJC_FILES = t_Views_TimelineDragging.m

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make
