# Tests for the command stack and editing commands (one tool per concern)
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Commands_Stack t_Commands_AddRemove \
	t_Commands_MoveTrimSplit t_Commands_Properties \
	t_Commands_TransitionsAndPasteboard t_Commands_UndoManager \
	t_Commands_MultiTrack t_Commands_BoundaryTransitions t_Commands_Markers \
	t_Commands_Geometry t_Commands_LengthChange t_Commands_Assets \
	t_Commands_TrackState t_Commands_Coalescing \
	t_Commands_Captions t_Commands_Waiting t_Commands_Format t_Commands_Range \
	t_Commands_Batch t_Commands_FilmEdits t_Commands_Notes \
	t_Commands_Speed


ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework \
	-I../../Model -I../../Commands

t_Commands_Stack_OBJC_FILES = t_Commands_Stack.m
t_Commands_Notes_OBJC_FILES = t_Commands_Notes.m
t_Commands_Speed_OBJC_FILES = t_Commands_Speed.m
t_Commands_AddRemove_OBJC_FILES = t_Commands_AddRemove.m
t_Commands_Coalescing_OBJC_FILES = t_Commands_Coalescing.m
t_Commands_Assets_OBJC_FILES = t_Commands_Assets.m
t_Commands_TrackState_OBJC_FILES = t_Commands_TrackState.m
t_Commands_MoveTrimSplit_OBJC_FILES = t_Commands_MoveTrimSplit.m
t_Commands_Properties_OBJC_FILES = t_Commands_Properties.m
t_Commands_TransitionsAndPasteboard_OBJC_FILES = \
	t_Commands_TransitionsAndPasteboard.m
t_Commands_UndoManager_OBJC_FILES = t_Commands_UndoManager.m
t_Commands_Markers_OBJC_FILES = t_Commands_Markers.m
t_Commands_LengthChange_OBJC_FILES = t_Commands_LengthChange.m
t_Commands_Captions_OBJC_FILES = t_Commands_Captions.m
t_Commands_Waiting_OBJC_FILES = t_Commands_Waiting.m
t_Commands_Batch_OBJC_FILES = t_Commands_Batch.m
t_Commands_FilmEdits_OBJC_FILES = t_Commands_FilmEdits.m
t_Commands_Format_OBJC_FILES = t_Commands_Format.m
t_Commands_Geometry_OBJC_FILES = t_Commands_Geometry.m
t_Commands_BoundaryTransitions_OBJC_FILES = t_Commands_BoundaryTransitions.m
t_Commands_MultiTrack_OBJC_FILES = t_Commands_MultiTrack.m
t_Commands_Range_OBJC_FILES = t_Commands_Range.m

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make
