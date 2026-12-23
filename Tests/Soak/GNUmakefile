# Random editing with undo, redo and reload (see t_Soak_Editing.m)
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Soak_Editing

t_Soak_Editing_OBJC_FILES = t_Soak_Editing.m \
	$(wildcard ../../Model/*.m) \
	../../Commands/VECommandStack.m ../../Commands/VEEditingCommands.m ../../Commands/VETimelineCommand.m ../../Commands/VECaptionTies.m \
	../../Commands/VEAddSoundCommand.m ../../Commands/VERemoveRangeCommand.m ../../Commands/VEClipStateCommand.m ../../Commands/VETrackStateCommand.m ../../Commands/VESetProjectValueCommand.m

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework \
	-I../../Model -I../../Commands -I../../Workers
# The model keeps clip and marker colors as NSColor.
ADDITIONAL_TOOL_LIBS += -lgnustep-gui

include $(GNUSTEP_MAKEFILES)/test-tool.make
