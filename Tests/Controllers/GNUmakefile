# Controller-layer tests (one tool per concern). They build real AppKit
# objects such as toolbar buttons, so run them with DISPLAY set.
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Controllers_SnappingIndicator t_Controllers_DocumentWindow \
	t_Controllers_Inspector t_Controllers_ProjectDocumentType \
	t_Controllers_DocumentRecovery t_Controllers_TitlePreview \
	t_Controllers_DocumentLifecycle t_Controllers_Markers \
	t_Controllers_RecentProjects t_Controllers_Relink \
	t_Controllers_RelinkMatching t_Controllers_RelinkList \
	t_Controllers_NewProject t_Controllers_Titles

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework

t_Controllers_SnappingIndicator_OBJC_FILES = t_Controllers_SnappingIndicator.m
t_Controllers_DocumentWindow_OBJC_FILES = t_Controllers_DocumentWindow.m
t_Controllers_Inspector_OBJC_FILES = t_Controllers_Inspector.m
t_Controllers_ProjectDocumentType_OBJC_FILES = \
	t_Controllers_ProjectDocumentType.m
t_Controllers_DocumentRecovery_OBJC_FILES = t_Controllers_DocumentRecovery.m
t_Controllers_TitlePreview_OBJC_FILES = t_Controllers_TitlePreview.m
t_Controllers_DocumentLifecycle_OBJC_FILES = t_Controllers_DocumentLifecycle.m
t_Controllers_Markers_OBJC_FILES = t_Controllers_Markers.m
t_Controllers_RecentProjects_OBJC_FILES = t_Controllers_RecentProjects.m
t_Controllers_Relink_OBJC_FILES = t_Controllers_Relink.m
t_Controllers_RelinkMatching_OBJC_FILES = t_Controllers_RelinkMatching.m
t_Controllers_RelinkList_OBJC_FILES = t_Controllers_RelinkList.m
t_Controllers_NewProject_OBJC_FILES = t_Controllers_NewProject.m
t_Controllers_Titles_OBJC_FILES = t_Controllers_Titles.m

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make
