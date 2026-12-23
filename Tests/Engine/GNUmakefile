# Engine-layer tests: probe, graph render, overlays/effects, XML, export
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Engine_Probe t_Engine_GraphRender \
	t_Engine_OverlaysEffects t_Engine_XML t_Engine_ExportTask \
	t_Engine_MultiTrack t_Engine_Transitions t_Engine_TransitionStability t_Engine_AudioPlayback \
	t_Engine_AudioEffects t_Engine_ExportProfile \
	t_Engine_ColorEffects t_Engine_Speed t_Engine_TitlePosition t_Engine_Subtitles \
	t_Engine_TrackMix t_Engine_Spectrum t_Engine_KeyframeStyles \
	t_Engine_EffectPlugins t_Engine_LargeProject t_Engine_FrameCache \
	t_Engine_AudioSync t_Engine_RenderCheck t_Engine_ExportFilm \
	t_Engine_Features t_Engine_EffectCheck t_Engine_SplitClips t_Engine_Memory t_Engine_OddSizes t_Engine_DiskGone t_Engine_CutsPlay t_Engine_PlaybackCost t_Engine_LongFilm t_Engine_MediaSet t_Engine_Credits t_Engine_TitleCache t_Engine_Proxies t_Engine_OverlayTransitions t_Engine_MissingMedia \
	t_Engine_SoundMix t_Engine_EnhanceVoice t_Engine_ClickRings t_Engine_Frame t_Engine_ColorSample \
	t_Engine_ExportSpeed

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework \
	-I../../Model -I../../Commands -I../../Engine

t_Engine_EnhanceVoice_OBJC_FILES = t_Engine_EnhanceVoice.m VETestFixtures.m \
	VETestMeasure.m ../../Voice/Tests/VoiceTestSound.m
t_Engine_Probe_OBJC_FILES = t_Engine_Probe.m VETestFixtures.m
t_Engine_GraphRender_OBJC_FILES = t_Engine_GraphRender.m VETestFixtures.m
t_Engine_OverlaysEffects_OBJC_FILES = t_Engine_OverlaysEffects.m VETestFixtures.m
t_Engine_XML_OBJC_FILES = t_Engine_XML.m VETestFixtures.m
t_Engine_ExportTask_OBJC_FILES = t_Engine_ExportTask.m VETestFixtures.m
t_Engine_MultiTrack_OBJC_FILES = t_Engine_MultiTrack.m VETestFixtures.m
t_Engine_Transitions_OBJC_FILES = t_Engine_Transitions.m VETestFixtures.m
t_Engine_TransitionStability_OBJC_FILES = t_Engine_TransitionStability.m VETestFixtures.m
t_Engine_AudioEffects_OBJC_FILES = t_Engine_AudioEffects.m VETestFixtures.m
t_Engine_AudioPlayback_OBJC_FILES = t_Engine_AudioPlayback.m VETestFixtures.m
t_Engine_ExportProfile_OBJC_FILES = t_Engine_ExportProfile.m VETestFixtures.m
t_Engine_ColorEffects_OBJC_FILES = t_Engine_ColorEffects.m VETestFixtures.m
t_Engine_Speed_OBJC_FILES = t_Engine_Speed.m VETestFixtures.m VETestMeasure.m
t_Engine_ClickRings_OBJC_FILES = t_Engine_ClickRings.m VETestFixtures.m
t_Engine_TitlePosition_OBJC_FILES = t_Engine_TitlePosition.m VETestFixtures.m
t_Engine_Subtitles_OBJC_FILES = t_Engine_Subtitles.m VETestFixtures.m
t_Engine_TrackMix_OBJC_FILES = t_Engine_TrackMix.m VETestFixtures.m
t_Engine_Spectrum_OBJC_FILES = t_Engine_Spectrum.m VETestFixtures.m
t_Engine_KeyframeStyles_OBJC_FILES = t_Engine_KeyframeStyles.m VETestFixtures.m
t_Engine_EffectPlugins_OBJC_FILES = t_Engine_EffectPlugins.m VETestFixtures.m
t_Engine_LargeProject_OBJC_FILES = t_Engine_LargeProject.m VETestFixtures.m
t_Engine_FrameCache_OBJC_FILES = t_Engine_FrameCache.m VETestFixtures.m
t_Engine_AudioSync_OBJC_FILES = t_Engine_AudioSync.m VETestFixtures.m
t_Engine_FrameCache_OBJC_FILES = t_Engine_FrameCache.m VETestFixtures.m
t_Engine_RenderCheck_OBJC_FILES = t_Engine_RenderCheck.m VETestFixtures.m VETestMeasure.m
t_Engine_ExportFilm_OBJC_FILES = t_Engine_ExportFilm.m VETestFixtures.m VETestMeasure.m
t_Engine_Features_OBJC_FILES = t_Engine_Features.m VETestFixtures.m
t_Engine_EffectCheck_HAS_RESOURCE_BUNDLE = yes
t_Engine_EffectCheck_RESOURCE_FILES = ../../Resources/TitleTemplates
t_Engine_EffectCheck_OBJC_FILES = t_Engine_EffectCheck.m VETestFixtures.m VETestMeasure.m
t_Engine_SplitClips_OBJC_FILES = t_Engine_SplitClips.m VETestFixtures.m VETestMeasure.m
t_Engine_Memory_OBJC_FILES = t_Engine_Memory.m VETestFixtures.m VETestMeasure.m
t_Engine_OddSizes_OBJC_FILES = t_Engine_OddSizes.m VETestFixtures.m VETestMeasure.m
t_Engine_DiskGone_OBJC_FILES = t_Engine_DiskGone.m VETestFixtures.m VETestMeasure.m
t_Engine_CutsPlay_OBJC_FILES = t_Engine_CutsPlay.m VETestFixtures.m VETestMeasure.m
t_Engine_PlaybackCost_OBJC_FILES = t_Engine_PlaybackCost.m VETestFixtures.m VETestMeasure.m
t_Engine_LongFilm_OBJC_FILES = t_Engine_LongFilm.m VETestFixtures.m VETestMeasure.m
t_Engine_MediaSet_OBJC_FILES = t_Engine_MediaSet.m VETestFixtures.m VETestMeasure.m
t_Engine_Credits_OBJC_FILES = t_Engine_Credits.m VETestFixtures.m VETestMeasure.m
t_Engine_TitleCache_OBJC_FILES = t_Engine_TitleCache.m VETestFixtures.m VETestMeasure.m
t_Engine_Proxies_OBJC_FILES = t_Engine_Proxies.m VETestFixtures.m VETestMeasure.m
t_Engine_ColorSample_OBJC_FILES = t_Engine_ColorSample.m VETestFixtures.m
t_Engine_Frame_OBJC_FILES = t_Engine_Frame.m VETestFixtures.m VETestMeasure.m
t_Engine_OverlayTransitions_OBJC_FILES = t_Engine_OverlayTransitions.m VETestFixtures.m VETestMeasure.m
t_Engine_MissingMedia_OBJC_FILES = t_Engine_MissingMedia.m VETestFixtures.m VETestMeasure.m
t_Engine_SoundMix_OBJC_FILES = t_Engine_SoundMix.m VETestFixtures.m VETestMeasure.m

t_Engine_ExportSpeed_OBJC_FILES = t_Engine_ExportSpeed.m VETestFixtures.m VETestMeasure.m
-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make
