# Workers-layer tests: probe, thumbnailer, waveform store, import queue
include $(GNUSTEP_MAKEFILES)/common.make

# The feed of the live stream exists only in a build with the upload (see
# GNUmakefile.options).
include ../../GNUmakefile.options.tests
ifneq ($(youtube),no)
WORKERS_FEED = ../../Workers/VELiveFeed.m
endif

TEST_TOOL_NAME = t_Workers_Probe t_Workers_Thumbnailer \
	t_Workers_Waveform t_Workers_ImportQueue t_Workers_PrepareAssets \
	t_Workers_Archive t_Workers_Capture t_Workers_Waiting t_VEProxyManager \
	t_Workers_ExportFinisher t_Workers_ImportOddFiles \
	t_Workers_VoiceCache t_Workers_PictureScan t_Workers_SoundScan \
	t_Workers_ImportWork t_Workers_CaptureFeed

t_Workers_Probe_OBJC_FILES = t_Workers_Probe.m VETestFixtures.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m ../../Workers/VEProbeWorker.m
t_Workers_Thumbnailer_OBJC_FILES = t_Workers_Thumbnailer.m VETestFixtures.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m ../../Workers/VEProbeWorker.m \
	../../Workers/VEThumbnailer.m ../../Workers/VEThumbnailCache.m \
	../../Workers/VEWaveformStore.m
t_Workers_Waveform_OBJC_FILES = t_Workers_Waveform.m VETestFixtures.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m ../../Workers/VEProbeWorker.m \
	../../Workers/VEWaveformStore.m
t_Workers_ImportQueue_OBJC_FILES = t_Workers_ImportQueue.m VETestFixtures.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m ../../Workers/VEBackgroundTask.m \
	../../Workers/VEProbeWorker.m ../../Workers/VEThumbnailer.m \
	../../Workers/VEThumbnailCache.m ../../Workers/VEWaveformStore.m \
	../../Workers/VEWaveformCache.m ../../Workers/VEImportQueue.m \
	../../Model/NSString+VEOrder.m

t_Workers_ImportOddFiles_OBJC_FILES = t_Workers_ImportOddFiles.m \
	VETestFixtures.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m ../../Workers/VEBackgroundTask.m \
	../../Workers/VEProbeWorker.m ../../Workers/VEThumbnailer.m \
	../../Workers/VEThumbnailCache.m ../../Workers/VEWaveformStore.m \
	../../Workers/VEWaveformCache.m ../../Workers/VEImportQueue.m \
	../../Model/NSString+VEOrder.m

t_Workers_ImportWork_OBJC_FILES = t_Workers_ImportWork.m VETestFixtures.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m ../../Workers/VEBackgroundTask.m \
	../../Workers/VEProbeWorker.m ../../Workers/VEThumbnailer.m \
	../../Workers/VEThumbnailCache.m ../../Workers/VEWaveformStore.m \
	../../Workers/VEWaveformCache.m ../../Workers/VEImportQueue.m \
	../../Model/NSString+VEOrder.m

t_Workers_PrepareAssets_OBJC_FILES = t_Workers_PrepareAssets.m VETestFixtures.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m ../../Workers/VEBackgroundTask.m \
	../../Workers/VEProbeWorker.m ../../Workers/VEThumbnailer.m \
	../../Workers/VEThumbnailCache.m ../../Workers/VEWaveformStore.m \
	../../Workers/VEWaveformCache.m ../../Workers/VEImportQueue.m \
	../../Model/NSString+VEOrder.m

t_Workers_ExportFinisher_OBJC_FILES = t_Workers_ExportFinisher.m VETestFixtures.m \
	../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m ../../Workers/VEExportFinisher.m

t_Workers_Archive_OBJC_FILES = t_Workers_Archive.m \
	$(wildcard ../../Model/*.m) ../../Workers/VEArchiveWriter.m

t_Workers_Waiting_OBJC_FILES = t_Workers_Waiting.m \
	../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m ../../Model/VEInputEvents.m \
	../../Workers/VEBackgroundTask.m ../../Workers/VEWaitingFinder.m
t_Workers_Capture_OBJC_FILES = t_Workers_Capture.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m \
	../../Model/VEInputEvents.m ../../Workers/VEProbeWorker.m \
	../../Workers/VECaptureSession.m ../../Workers/VECaptureSource.m \
	../../Model/NSString+VEOrder.m \
	../../Workers/VECaptureProcess.m $(WORKERS_FEED) \
	../../Workers/VECaptureTools.m ../../Workers/VESoundInput.m \
	../../Workers/VEJackLink.m \
	../../Workers/VEXConnection.m

t_Workers_CaptureFeed_OBJC_FILES = t_Workers_CaptureFeed.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m \
	../../Model/VEInputEvents.m ../../Workers/VEProbeWorker.m \
	../../Workers/VECaptureSession.m ../../Workers/VECaptureSource.m \
	../../Model/NSString+VEOrder.m \
	../../Workers/VECaptureProcess.m $(WORKERS_FEED) \
	../../Workers/VECaptureTools.m ../../Workers/VESoundInput.m \
	../../Workers/VEJackLink.m \
	../../Workers/VEXConnection.m

t_Workers_PictureScan_OBJC_FILES = t_Workers_PictureScan.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m \
	../../Workers/VEBackgroundTask.m ../../Workers/VEProbeWorker.m \
	../../Workers/VEWaveformStore.m ../../Workers/VEPictureScanReader.m \
	../../Workers/VEPictureScanStore.m \
	../../Workers/VEPictureScanLook.m ../../Workers/VEPictureScan.m
t_Workers_SoundScan_OBJC_FILES = t_Workers_SoundScan.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m \
	../../Workers/VEBackgroundTask.m ../../Workers/VEProbeWorker.m \
	../../Workers/VEWaveformStore.m ../../Workers/VEPictureScanReader.m \
	../../Workers/VEPictureScanStore.m \
	../../Workers/VESoundScan.m

t_VEProxyManager_OBJC_FILES = t_VEProxyManager.m VETestFixtures.m \
	../../Model/VEMediaAsset.m ../../Model/VEToolLocator.m ../../Model/NSTask+VELaunch.m ../../Workers/VEBackgroundTask.m \
	../../Workers/VEProbeWorker.m ../../Workers/VEWaveformStore.m \
	../../Workers/VEProxyManager.m ../../Workers/VEProxyGenerator.m \
	../../Workers/VEDecodeSpeed.m

t_Workers_VoiceCache_OBJC_FILES = t_Workers_VoiceCache.m \
	$(wildcard ../../Model/*.m) ../../Workers/VEWaveformStore.m \
	../../Workers/VEProbeWorker.m \
	../../Workers/VEVoiceCache.m $(wildcard ../../Voice/*.m) \
	../../Voice/Tests/VoiceTestSound.m

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make
