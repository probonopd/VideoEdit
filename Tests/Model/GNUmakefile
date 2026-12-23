# Tests for the MLT-free model layer (one tool per concern)
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Model_Asset t_Model_Clip t_Model_Keyframes \
	t_Model_EffectsCatalog t_Model_TimelineStoryline t_Model_ProjectPersistence \
	t_Model_Relink t_VEKeyframeAnimation t_VEAutoMotionPreset t_VEDuckingEffect \
	t_Model_MultiTrack t_VETimeline t_Model_Transitions t_Model_Recovery \
	t_Model_Markers t_Model_AudioEffects t_Model_Ownership \
	t_Model_Timecode t_Model_ToolLocator t_Model_Subtitles t_Model_Preferences \
	t_Model_Translations t_Model_FreezeFrame t_Model_SafeFile \
	t_Model_InputEvents t_Model_CopyPlan t_Model_Zoom t_Model_TaskLaunch t_Model_ClipEdits t_Model_NumberText \
	t_Model_NameOrder

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I../../Model

t_Model_Asset_OBJC_FILES = t_Model_Asset.m
t_Model_Clip_OBJC_FILES = t_Model_Clip.m
t_Model_FreezeFrame_OBJC_FILES = t_Model_FreezeFrame.m
t_Model_SafeFile_OBJC_FILES = t_Model_SafeFile.m $(MODEL_SOURCES)
t_Model_InputEvents_OBJC_FILES = t_Model_InputEvents.m $(MODEL_SOURCES)
t_Model_Zoom_OBJC_FILES = t_Model_Zoom.m $(MODEL_SOURCES)
t_Model_CopyPlan_OBJC_FILES = t_Model_CopyPlan.m $(MODEL_SOURCES)
t_Model_ClipEdits_OBJC_FILES = t_Model_ClipEdits.m $(MODEL_SOURCES)
t_Model_TaskLaunch_OBJC_FILES = t_Model_TaskLaunch.m $(MODEL_SOURCES)
t_Model_NumberText_OBJC_FILES = t_Model_NumberText.m $(MODEL_SOURCES)
t_Model_NameOrder_OBJC_FILES = t_Model_NameOrder.m $(MODEL_SOURCES)
t_Model_Keyframes_OBJC_FILES = t_Model_Keyframes.m
t_Model_EffectsCatalog_OBJC_FILES = t_Model_EffectsCatalog.m
t_Model_TimelineStoryline_OBJC_FILES = t_Model_TimelineStoryline.m
t_Model_ProjectPersistence_OBJC_FILES = t_Model_ProjectPersistence.m
t_Model_Relink_OBJC_FILES = t_Model_Relink.m $(MODEL_SOURCES)
t_VEKeyframeAnimation_OBJC_FILES = t_VEKeyframeAnimation.m $(MODEL_SOURCES)
t_VEAutoMotionPreset_OBJC_FILES = t_VEAutoMotionPreset.m $(MODEL_SOURCES)
t_VEDuckingEffect_OBJC_FILES = t_VEDuckingEffect.m $(MODEL_SOURCES)
t_Model_MultiTrack_OBJC_FILES = t_Model_MultiTrack.m $(MODEL_SOURCES)
t_Model_Transitions_OBJC_FILES = t_Model_Transitions.m $(MODEL_SOURCES)
t_Model_Recovery_OBJC_FILES = t_Model_Recovery.m $(MODEL_SOURCES)
t_Model_Markers_OBJC_FILES = t_Model_Markers.m $(MODEL_SOURCES)
t_Model_AudioEffects_OBJC_FILES = t_Model_AudioEffects.m $(MODEL_SOURCES)
t_Model_Ownership_OBJC_FILES = t_Model_Ownership.m $(MODEL_SOURCES)
t_Model_Timecode_OBJC_FILES = t_Model_Timecode.m $(MODEL_SOURCES)
t_Model_ToolLocator_OBJC_FILES = t_Model_ToolLocator.m $(MODEL_SOURCES)
t_Model_Subtitles_OBJC_FILES = t_Model_Subtitles.m $(MODEL_SOURCES)
t_Model_Preferences_OBJC_FILES = t_Model_Preferences.m $(MODEL_SOURCES)
t_Model_Translations_OBJC_FILES = t_Model_Translations.m $(MODEL_SOURCES)
t_VETimeline_OBJC_FILES = t_VETimeline.m $(MODEL_SOURCES) \
	../../Commands/VECommandStack.m ../../Commands/VEEditingCommands.m ../../Commands/VETimelineCommand.m ../../Commands/VECaptionTies.m

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make
