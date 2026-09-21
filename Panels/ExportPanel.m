/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ExportPanel.h"

#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"

#import "VEExportTask.h"
#import "VEMLTEngine.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEMediaEngine.h"
#import "VEProjectSettings.h"

static NSString * const kExportPresetWeb = @"Web";
static NSString * const kExportPresetHD = @"HD";
static NSString * const kExportPresetFullHD = @"Full HD";
static NSString * const kExportPreset4K = @"4K";
static NSString * const kExportPresetCustom = @"Custom";

static NSString * const kFormatMP4 = @"mp4";
static NSString * const kFormatWebM = @"webm";
static NSString * const kFormatMOV = @"mov";
static NSString * const kFormatMKVI = @"mkv";

@interface ExportPanel ()

@property (nonatomic, retain) NSWindow *exportWindow;
@property (nonatomic, retain) NSWindow *progressWindow;
@property (nonatomic, retain) NSPopUpButton *presetPopup;
@property (nonatomic, retain) NSPopUpButton *formatPopup;
@property (nonatomic, retain) NSTextField *widthField;
@property (nonatomic, retain) NSTextField *heightField;
@property (nonatomic, retain) NSTextField *fpsField;
@property (nonatomic, retain) NSTextField *outputPathField;
@property (nonatomic, retain) NSProgressIndicator *progressBar;
@property (nonatomic, retain) NSTextField *elapsedField;
@property (nonatomic, retain) NSTextField *etaField;
@property (nonatomic, retain) NSTextField *progressLabel;
@property (nonatomic, retain) NSTextField *destinationLabel;
@property (nonatomic, retain) NSButton *cancelButton;
@property (nonatomic, retain) NSButton *revealButton;
@property (nonatomic, retain) VEExportTask *exportTask;
@property (nonatomic, assign) VEExportPreset selectedPreset;
@property (nonatomic, retain) NSURL *outputURL;
@property (nonatomic, retain) NSTimer *progressTimer;
@property (nonatomic, retain) NSDate *exportStartDate;
@property (nonatomic, retain) NSButton *gpuRadioNone;
@property (nonatomic, retain) NSButton *gpuRadioAuto;
@property (nonatomic, retain) NSButton *gpuRadioVAAPI;
@property (nonatomic, retain) NSButton *gpuRadioNVENC;
@property (nonatomic, retain) NSTextField *gpuTooltipField;
@property (nonatomic, retain) NSPopUpButton *codecPopup;
@property (nonatomic, retain) NSSlider *videoBitrateSlider;
@property (nonatomic, retain) NSTextField *videoBitrateLabel;
@property (nonatomic, retain) NSPopUpButton *audioBitratePopup;
@property (nonatomic, retain) NSSlider *gopSlider;
@property (nonatomic, retain) NSTextField *gopLabel;
@property (nonatomic, retain) NSButton *watermarkCheckbox;
@property (nonatomic, retain) NSTextField *watermarkTextField;
@property (nonatomic, retain) NSPopUpButton *watermarkPositionPopup;
@property (nonatomic, retain) NSSlider *watermarkOpacitySlider;
@property (nonatomic, retain) NSButton *watermarkBrowseButton;
@property (nonatomic, retain) NSButton *audioOnlyCheckbox;
@property (nonatomic, retain) NSButton *chaptersCheckbox;

@end

@implementation ExportPanel

+ (instancetype)sharedPanel
{
  static ExportPanel *shared = nil;
  if (shared == nil)
    shared = [[ExportPanel alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _selectedPreset = VEExportPresetFullHD;
    }
  return self;
}

- (void)dealloc
{
  [_exportWindow release];
  [_progressWindow release];
  [_presetPopup release];
  [_formatPopup release];
  [_widthField release];
  [_heightField release];
  [_fpsField release];
  [_outputPathField release];
  [_progressBar release];
  [_elapsedField release];
  [_etaField release];
  [_progressLabel release];
  [_destinationLabel release];
  [_cancelButton release];
  [_revealButton release];
  [_exportTask release];
  [_outputURL release];
  [_progressTimer invalidate];
  [_progressTimer release];
  [_exportStartDate release];
  [_gpuRadioNone release];
  [_gpuRadioAuto release];
  [_gpuRadioVAAPI release];
  [_gpuRadioNVENC release];
  [_gpuTooltipField release];
  [_codecPopup release];
  [_videoBitrateSlider release];
  [_videoBitrateLabel release];
  [_audioBitratePopup release];
  [_gopSlider release];
  [_gopLabel release];
  [_watermarkCheckbox release];
  [_watermarkTextField release];
  [_watermarkPositionPopup release];
  [_watermarkOpacitySlider release];
  [_watermarkBrowseButton release];
  [_audioOnlyCheckbox release];
  [_chaptersCheckbox release];
  [super dealloc];
}

#pragma mark - Public API

- (void)showExportPanel
{
  if (_exportWindow == nil)
    [self buildExportWindow];

  [_exportWindow center];
  [_exportWindow makeKeyAndOrderFront: nil];
}

- (void)showProgressPanel
{
  if (_progressWindow == nil)
    [self buildProgressWindow];

  [_progressBar setDoubleValue: 0.0];
  [_elapsedField setStringValue: @"Elapsed: 00:00"];
  [_etaField setStringValue: @"ETA: --:--"];
  [_progressLabel setStringValue: @"Exporting..."];
  [_destinationLabel setStringValue: _outputURL != nil
    ? [_outputURL path] : @""];
  [_cancelButton setTitle: @"Cancel"];
  [_revealButton setEnabled: NO];

  [_progressWindow center];
  [_progressWindow makeKeyAndOrderFront: nil];
}

- (void)cancelExport
{
  if (_exportTask != nil && [_exportTask isRunning])
    [_exportTask cancel];
}

#pragma mark - Preset Application

- (void)applyPreset:(VEExportPreset)preset
{
  _selectedPreset = preset;

  switch (preset)
    {
      case VEExportPresetWeb:
        [_widthField setStringValue: @"1280"];
        [_heightField setStringValue: @"720"];
        [_fpsField setStringValue: @"30"];
        break;
      case VEExportPresetHD:
        [_widthField setStringValue: @"1280"];
        [_heightField setStringValue: @"720"];
        [_fpsField setStringValue: @"30"];
        break;
      case VEExportPresetFullHD:
        [_widthField setStringValue: @"1920"];
        [_heightField setStringValue: @"1080"];
        [_fpsField setStringValue: @"30"];
        break;
      case VEExportPreset4K:
        [_widthField setStringValue: @"3840"];
        [_heightField setStringValue: @"2160"];
        [_fpsField setStringValue: @"30"];
        break;
      case VEExportPresetiPhone:
        [_widthField setStringValue: @"750"];
        [_heightField setStringValue: @"1334"];
        [_fpsField setStringValue: @"30"];
        break;
      case VEExportPresetiPhoneHD:
        [_widthField setStringValue: @"1242"];
        [_heightField setStringValue: @"2208"];
        [_fpsField setStringValue: @"60"];
        break;
      case VEExportPresetiPad:
        [_widthField setStringValue: @"1536"];
        [_heightField setStringValue: @"2048"];
        [_fpsField setStringValue: @"30"];
        break;
      case VEExportPresetiPadPro:
        [_widthField setStringValue: @"2048"];
        [_heightField setStringValue: @"2732"];
        [_fpsField setStringValue: @"60"];
        break;
      case VEExportPresetAndroidPhoneHD:
        [_widthField setStringValue: @"720"];
        [_heightField setStringValue: @"1280"];
        [_fpsField setStringValue: @"30"];
        break;
      case VEExportPresetAndroidPhoneFHD:
        [_widthField setStringValue: @"1080"];
        [_heightField setStringValue: @"1920"];
        [_fpsField setStringValue: @"30"];
        break;
      case VEExportPresetAndroidTablet:
        [_widthField setStringValue: @"1200"];
        [_heightField setStringValue: @"1920"];
        [_fpsField setStringValue: @"30"];
        break;
      case VEExportPresetCustom:
        break;
    }
}

- (void)presetChanged:(id)sender
{
  NSInteger index = [_presetPopup indexOfSelectedItem];
  [self applyPreset:index];
}

- (void)browseOutputPath:(id)sender
{
  (void)sender;
  NSSavePanel *panel = [NSSavePanel savePanel];
  [panel setTitle: @"Export"];
  [panel setPrompt: @"Export"];
  [panel setNameFieldStringValue: @"export.mp4"];
  [panel setAllowedFileTypes: @[@"mp4", @"mov", @"avi", @"mkv"]];

  NSInteger result = [panel runModal];
  if (result == NSOKButton)
    {
      [_outputPathField setStringValue: panel.filename];
    }
}

- (void)startExport:(id)sender
{
  (void)sender;

  NSString *path = _outputPathField.stringValue;
  if (path.length == 0)
    {
      NSAlert *alert = [NSAlert alertWithMessageText: @"No Output Path"
                                       defaultButton: @"OK"
                                     alternateButton: nil
                                         otherButton: nil
                           informativeTextWithFormat: @"Please select an output path."];
      [alert beginSheetModalForWindow: _exportWindow completionHandler: nil];
      return;
    }

  self.outputURL = [NSURL fileURLWithPath: path];

  NSInteger width = [_widthField.stringValue integerValue];
  NSInteger height = [_heightField.stringValue integerValue];
  double fps = [_fpsField.stringValue doubleValue];
  if (width <= 0 || height <= 0 || fps <= 0)
    {
      NSAlert *alert = [NSAlert alertWithMessageText: @"Invalid Settings"
                                       defaultButton: @"OK"
                                     alternateButton: nil
                                         otherButton: nil
                           informativeTextWithFormat: @"Width, height, and fps must be positive values."];
      [alert beginSheetModalForWindow: _exportWindow completionHandler: nil];
      return;
    }

  NSString *format = kFormatMP4;
  NSInteger formatIndex = [_formatPopup indexOfSelectedItem];
  switch (formatIndex)
    {
      case 0: format = kFormatMP4; break;
      case 1: format = kFormatWebM; break;
      case 2: format = kFormatMOV; break;
      case 3: format = kFormatMKVI; break;
    }

  VEExportGpuType gpuType = VEExportGpuTypeNone;
  if (_gpuRadioAuto.state == NSOnState)
    gpuType = VEExportGpuTypeAuto;
  else if (_gpuRadioVAAPI.state == NSOnState)
    gpuType = VEExportGpuTypeVAAPI;
  else if (_gpuRadioNVENC.state == NSOnState)
    gpuType = VEExportGpuTypeNVENC;

  VEExportCodec codec = VEExportCodecH264;
  NSInteger codecIndex = [_codecPopup indexOfSelectedItem];
  switch (codecIndex)
    {
      case 0: codec = VEExportCodecH264; break;
      case 1: codec = VEExportCodecH265; break;
      case 2: codec = VEExportCodecVP9; break;
      case 3: codec = VEExportCodecAV1; break;
    }

  NSInteger videoBitrate = (NSInteger)_videoBitrateSlider.doubleValue;
  NSInteger audioBitrate = 192;
  NSInteger audioIndex = [_audioBitratePopup indexOfSelectedItem];
  switch (audioIndex)
    {
      case 0: audioBitrate = 128; break;
      case 1: audioBitrate = 192; break;
      case 2: audioBitrate = 256; break;
      case 3: audioBitrate = 320; break;
    }

  double fpsDouble = [_fpsField.stringValue doubleValue];
  NSInteger gopFrames = (NSInteger)(fpsDouble * _gopSlider.doubleValue);

  NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithDictionary: @{
    VEExportWidthKey: @(width),
    VEExportHeightKey: @(height),
    VEExportFPSKey: @(fps),
    VEExportFormatKey: format,
    VEExportCodecKey: @(codec),
    VEExportVideoBitrateKey: @(videoBitrate),
    VEExportAudioBitrateKey: @(audioBitrate),
    VEExportGOPKey: @(gopFrames)
  }];

  if (gpuType != VEExportGpuTypeNone)
    settings[VEExportGpuTypeKey] = @(gpuType);

  if (_audioOnlyCheckbox.state == NSOnState)
    settings[VEExportAudioOnlyKey] = @YES;

  if (_watermarkCheckbox.state == NSOnState)
    {
      settings[VEExportWatermarkEnabledKey] = @YES;
      NSString *watermarkText = _watermarkTextField.stringValue;
      if (watermarkText.length > 0)
        settings[VEExportWatermarkTextKey] = watermarkText;
      settings[VEExportWatermarkPositionKey] = @([_watermarkPositionPopup indexOfSelectedItem]);
      settings[VEExportWatermarkOpacityKey] = @(_watermarkOpacitySlider.doubleValue);
    }
  else
    {
      settings[VEExportWatermarkEnabledKey] = @NO;
    }

  if (_chaptersCheckbox.state == NSOnState && _project.timeline.markers.count > 0)
    {
      settings[VEExportIncludeChaptersKey] = @YES;
      NSMutableArray *markerDicts = [NSMutableArray array];
      for (VETimelineMarker *marker in _project.timeline.markers)
        {
          [markerDicts addObject:@{
            @"time": @(marker.time),
            @"label": marker.label ?: @"Chapter"
          }];
        }
      settings[@"markers"] = markerDicts;
    }

  [_exportWindow close];
  [self showProgressPanel];

  [self beginExportWithSettings: settings];
}

- (void)beginExportWithSettings:(NSDictionary *)settings
{
  if (_project == nil || _project.timeline == nil)
    {
      NSError *noProjectError =
        [NSError errorWithDomain: VEMediaEngineErrorDomain
                            code: VEMediaEngineErrorRenderFailed
                        userInfo:
              @{ NSLocalizedDescriptionKey:
                   @"No project to export." }];
      [self exportDidFailWithError: noProjectError];
      return;
    }

  /* Built for the export's own profile, not the preview's: the film
   * would run too fast or too slow when melt encodes a graph whose frame
   * numbers mean another frame rate. */
  NSError *graphError = nil;
  NSString *xmlString =
    [VEMLTEngine exportXMLStringForProject: _project
                                     width: [settings[VEExportWidthKey]
                                              integerValue]
                                    height: [settings[VEExportHeightKey]
                                              integerValue]
                                       fps: [settings[VEExportFPSKey]
                                              doubleValue]
                                     error: &graphError];
  if (xmlString == nil)
    {
      [self exportDidFailWithError: graphError];
      return;
    }

  if (_exportTask != nil)
    {
      [_exportTask release];
      _exportTask = nil;
    }
  [_exportStartDate release];
  _exportStartDate = [[NSDate alloc] init];
  _exportTask = [[VEExportTask alloc] initWithXMLString: xmlString
                                              outputURL: _outputURL
                                               settings: settings];

  __block ExportPanel *blockSelf = self;
  _exportTask.completionHandler = ^(NSURL *outputURL, NSError *error) {
    [blockSelf exportDidComplete: outputURL error: error];
  };

  _exportTask.progressHandler = ^(double fraction, double elapsed) {
    [blockSelf exportDidUpdateProgress: fraction elapsed: elapsed];
  };

  _exportStartDate = [[NSDate alloc] init];
  [_exportTask start];

  _progressTimer = [[NSTimer scheduledTimerWithTimeInterval: 0.5
                                                    target: self
                                                  selector: @selector(updateProgressTimer:)
                                                  userInfo: nil
                                                   repeats: YES] retain];
}

- (void)updateProgressTimer:(NSTimer *)timer
{
  (void)timer;
  if (_exportStartDate == nil)
    return;

  NSTimeInterval elapsed = -[_exportStartDate timeIntervalSinceNow];
  double progress = [_exportTask progress];

  NSString *elapsedStr = [self formatTime: elapsed];
  [_elapsedField setStringValue: [NSString stringWithFormat: @"Elapsed: %@", elapsedStr]];

  if (progress > 0.01)
    {
      double totalEstimate = elapsed / progress;
      double eta = totalEstimate - elapsed;
      if (eta < 0)
        eta = 0;
      NSString *etaStr = [self formatTime: eta];
      [_etaField setStringValue: [NSString stringWithFormat: @"ETA: %@", etaStr]];
    }

  [_progressBar setDoubleValue: progress * 100.0];
  [_progressLabel setStringValue: [NSString stringWithFormat: @"Exporting... %.0f%%", progress * 100.0]];
}

- (NSString *)formatTime:(NSTimeInterval)seconds
{
  NSInteger total = (NSInteger)(seconds + 0.5);
  NSInteger min = total / 60;
  NSInteger sec = total % 60;
  return [NSString stringWithFormat: @"%02ld:%02ld", (long)min, (long)sec];
}

- (void)exportDidUpdateProgress:(double)fraction elapsed:(NSTimeInterval)elapsed
{
  (void)fraction;
  (void)elapsed;
}

- (void)exportDidComplete:(NSURL *)outputURL error:(NSError *)error
{
  [_progressTimer invalidate];
  _progressTimer = nil;

  if (error != nil)
    {
      [self exportDidFailWithError: error];
      return;
    }

  [_progressLabel setStringValue: @"Export Complete!"];
  [_progressBar setDoubleValue: 100.0];
  [_cancelButton setTitle: @"Close"];
  [_revealButton setEnabled: YES];
}

- (void)exportDidFailWithError:(NSError *)error
{
  [_progressTimer invalidate];
  _progressTimer = nil;

  [_progressWindow close];

  NSString *message = error.localizedDescription ?: @"An unknown error occurred.";
  NSString *details = error.localizedRecoverySuggestion;
  if (details.length > 0)
    message = [NSString stringWithFormat: @"%@\n\n%@", message, details];

  /* The themed alert already follows the dialog metrics and scrolls long
   * exporter output instead of growing past the screen. */
  NSAlert *alert = [[NSAlert alloc] init];
  [alert setAlertStyle: NSWarningAlertStyle];
  [alert setMessageText: @"Export Failed"];
  [alert setInformativeText: message];
  [alert addButtonWithTitle: @"OK"];
  [alert runModal];
  [alert release];
}

- (void)cancelProgress:(id)sender
{
  (void)sender;
  if ([_exportTask isRunning])
    {
      [_exportTask cancel];
    }
  else
    {
      [_progressWindow close];
      [_exportWindow makeKeyAndOrderFront: nil];
    }
}

- (void)revealOutput:(id)sender
{
  (void)sender;
  if (_outputURL != nil)
    {
      NSWorkspace *ws = [NSWorkspace sharedWorkspace];
      [ws selectFile: _outputURL.path inFileViewerRootedAtPath: @""];
    }
}

#pragma mark - Window Building

- (void)buildExportWindow
{
  /* Wide enough for the four GPU choices on one line, which keeps the
   * tallest pane, and so the window, within the dialog height limit. */
  const CGFloat contentWidth = 560;
  const CGFloat paneInset = METRICS_SPACE_16;
  const CGFloat popupWidth = 200;
  const CGFloat numberWidth = 80;
  const CGFloat sliderWidth = 200;
  const CGFloat valueWidth = 80;

  _exportWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, contentWidth, 300)
                                             styleMask: (NSTitledWindowMask
                                                        | NSClosableWindowMask
                                                        | NSMiniaturizableWindowMask)
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
  [_exportWindow setTitle: @"Export Movie"];
  [_exportWindow setDelegate: self];
  [_exportWindow setReleasedWhenClosed: NO];

  NSView *content = _exportWindow.contentView;
  NSTabView *tabView = [[NSTabView alloc] initWithFrame:
    NSMakeRect(0, 0, contentWidth - METRICS_CONTENT_SIDE_MARGIN * 2, 300)];
  NSRect paneFrame = [tabView contentRect];

  /* One label column for all panes so that switching tabs does not shift
   * the controls sideways. */
  CGFloat labelWidth = [VEDialogLayout widthOfLabels: @[
    @"Preset:", @"Output Path:", @"Format:", @"Resolution:", @"Frame Rate:",
    @"Text:", @"Position:", @"Opacity:", @"Codec:", @"Video Bitrate:",
    @"Audio Bitrate:", @"GOP Size:", @"GPU Acceleration:"]];

  NSView *generalPane = [[[NSView alloc] initWithFrame: paneFrame] autorelease];
  VEDialogLayout *general = [[[VEDialogLayout alloc] initWithView: generalPane
                                                              left: paneInset
                                                        labelWidth: labelWidth] autorelease];
  CGFloat fieldWidth = NSWidth(paneFrame) - paneInset - [general controlX];

  _presetPopup = [[VEDialogLayout popUpButtonWithItems: @[kExportPresetWeb, kExportPresetHD, kExportPresetFullHD, kExportPreset4K, kExportPresetCustom]
                                                 width: popupWidth] retain];
  [_presetPopup selectItemAtIndex: _selectedPreset];
  [_presetPopup setTarget: self];
  [_presetPopup setAction: @selector(presetChanged:)];
  [general addRowWithLabel: @"Preset:" controls: @[_presetPopup]];

  NSButton *browseButton = [VEDialogLayout pushButtonWithTitle: @"Browse..."
                                                        target: self
                                                        action: @selector(browseOutputPath:)];
  _outputPathField = [[VEDialogLayout textFieldWithWidth:
    fieldWidth - METRICS_SPACE_12 - NSWidth([browseButton frame])] retain];
  [_outputPathField setPlaceholderString: @"/path/to/export.mp4"];
  [general addRowWithLabel: @"Output Path:" controls: @[_outputPathField, browseButton]];

  _formatPopup = [[VEDialogLayout popUpButtonWithItems: @[@"MP4", @"WebM", @"QuickTime MOV", @"Matroska MKV"]
                                                 width: popupWidth] retain];
  [_formatPopup selectItemAtIndex: 0];
  [general addRowWithLabel: @"Format:" controls: @[_formatPopup]];

  _widthField = [[VEDialogLayout textFieldWithWidth: numberWidth] retain];
  [_widthField setStringValue: @"1920"];
  _heightField = [[VEDialogLayout textFieldWithWidth: numberWidth] retain];
  [_heightField setStringValue: @"1080"];
  [general addRowWithLabel: @"Resolution:"
                  controls: @[_widthField, [VEDialogLayout labelWithString: @"x"], _heightField]];

  _fpsField = [[VEDialogLayout textFieldWithWidth: numberWidth] retain];
  [_fpsField setStringValue: @"30"];
  [general addRowWithLabel: @"Frame Rate:"
                  controls: @[_fpsField, [VEDialogLayout labelWithString: @"fps"]]];

  [general beginGroup];
  _audioOnlyCheckbox = [[VEDialogLayout checkboxWithTitle: @"Audio Only"
                                                   target: self
                                                   action: @selector(audioOnlyToggled:)] retain];
  _chaptersCheckbox = [[VEDialogLayout checkboxWithTitle: @"Include Chapter Markers"
                                                  target: self
                                                  action: @selector(chaptersToggled:)] retain];
  [general addToggleRowWithLabel: nil controls: @[_audioOnlyCheckbox, _chaptersCheckbox]];

  NSView *watermarkPane = [[[NSView alloc] initWithFrame: paneFrame] autorelease];
  VEDialogLayout *watermark = [[[VEDialogLayout alloc] initWithView: watermarkPane
                                                                left: paneInset
                                                          labelWidth: labelWidth] autorelease];

  _watermarkCheckbox = [[VEDialogLayout checkboxWithTitle: @"Add Watermark"
                                                   target: self
                                                   action: @selector(watermarkToggled:)] retain];
  [watermark addToggleRowWithLabel: nil controls: @[_watermarkCheckbox]];

  [watermark beginGroup];
  _watermarkBrowseButton = [[VEDialogLayout pushButtonWithTitle: @"Browse..."
                                                         target: self
                                                         action: @selector(watermarkBrowseImage:)] retain];
  [_watermarkBrowseButton setEnabled: NO];
  _watermarkTextField = [[VEDialogLayout textFieldWithWidth:
    fieldWidth - METRICS_SPACE_12 - NSWidth([_watermarkBrowseButton frame])] retain];
  [_watermarkTextField setPlaceholderString: @"Enter watermark text"];
  [_watermarkTextField setEnabled: NO];
  [watermark addRowWithLabel: @"Text:"
                    controls: @[_watermarkTextField, _watermarkBrowseButton]];

  _watermarkPositionPopup = [[VEDialogLayout popUpButtonWithItems: @[@"Top Left", @"Top Right", @"Bottom Left", @"Bottom Right", @"Center"]
                                                            width: popupWidth] retain];
  [_watermarkPositionPopup selectItemAtIndex: 3];
  [_watermarkPositionPopup setEnabled: NO];
  [watermark addRowWithLabel: @"Position:" controls: @[_watermarkPositionPopup]];

  _watermarkOpacitySlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                                    minValue: 0.1
                                                    maxValue: 1.0] retain];
  [_watermarkOpacitySlider setDoubleValue: 0.7];
  [_watermarkOpacitySlider setEnabled: NO];
  [watermark addRowWithLabel: @"Opacity:" controls: @[_watermarkOpacitySlider]];

  NSView *advancedPane = [[[NSView alloc] initWithFrame: paneFrame] autorelease];
  VEDialogLayout *advanced = [[[VEDialogLayout alloc] initWithView: advancedPane
                                                               left: paneInset
                                                         labelWidth: labelWidth] autorelease];

  _codecPopup = [[VEDialogLayout popUpButtonWithItems: @[@"H.264", @"H.265/HEVC", @"VP9", @"AV1"]
                                                width: popupWidth] retain];
  [_codecPopup selectItemAtIndex: 0];
  [advanced addRowWithLabel: @"Codec:" controls: @[_codecPopup]];

  _videoBitrateSlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                                minValue: 1000
                                                maxValue: 20000] retain];
  [_videoBitrateSlider setDoubleValue: 8000];
  [_videoBitrateSlider setTarget: self];
  [_videoBitrateSlider setAction: @selector(videoBitrateChanged:)];
  _videoBitrateLabel = [[VEDialogLayout valueLabelWithString: @"8000 kbps"
                                                       width: valueWidth] retain];
  [advanced addRowWithLabel: @"Video Bitrate:"
                   controls: @[_videoBitrateSlider, _videoBitrateLabel]];

  _audioBitratePopup = [[VEDialogLayout popUpButtonWithItems: @[@"128 kbps", @"192 kbps", @"256 kbps", @"320 kbps"]
                                                       width: popupWidth] retain];
  [_audioBitratePopup selectItemAtIndex: 1];
  [advanced addRowWithLabel: @"Audio Bitrate:" controls: @[_audioBitratePopup]];

  _gopSlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                       minValue: 1
                                       maxValue: 30] retain];
  [_gopSlider setDoubleValue: 12];
  [_gopSlider setTarget: self];
  [_gopSlider setAction: @selector(gopSizeChanged:)];
  _gopLabel = [[VEDialogLayout valueLabelWithString: @"12 sec"
                                              width: valueWidth] retain];
  [advanced addRowWithLabel: @"GOP Size:" controls: @[_gopSlider, _gopLabel]];

  [advanced beginGroup];
  /* Known before sizing the radio, since its title decides its width. */
  NSString *autoTitle = ([VEExportTask vaapiAvailable] || [VEExportTask nvencAvailable])
                        ? @"Auto" : @"Auto (none)";
  _gpuRadioNone = [[VEDialogLayout radioButtonWithTitle: @"None"
                                                 target: self
                                                 action: @selector(gpuRadioChanged:)] retain];
  _gpuRadioAuto = [[VEDialogLayout radioButtonWithTitle: autoTitle
                                                 target: self
                                                 action: @selector(gpuRadioChanged:)] retain];
  [_gpuRadioAuto setState: NSOnState];
  [_gpuRadioAuto setToolTip: [self detectGpuForTooltip] ?: @"No GPU detected"];
  _gpuRadioVAAPI = [[VEDialogLayout radioButtonWithTitle: @"VAAPI"
                                                  target: self
                                                  action: @selector(gpuRadioChanged:)] retain];
  [_gpuRadioVAAPI setToolTip: @"Intel VAAPI (via iHD driver)"];
  _gpuRadioNVENC = [[VEDialogLayout radioButtonWithTitle: @"NVENC"
                                                  target: self
                                                  action: @selector(gpuRadioChanged:)] retain];
  [_gpuRadioNVENC setToolTip: @"NVIDIA NVENC"];
  [advanced addToggleRowWithLabel: @"GPU Acceleration:"
                         controls: @[_gpuRadioNone, _gpuRadioAuto, _gpuRadioVAAPI, _gpuRadioNVENC]];
  [self updateGpuRadioStates];

  NSArray *panes = @[
    @[@"General", generalPane, general],
    @[@"Watermark", watermarkPane, watermark],
    @[@"Advanced", advancedPane, advanced]
  ];
  CGFloat paneHeight = 0;
  for (NSArray *pane in panes)
    {
      VEDialogLayout *form = pane[2];
      paneHeight = MAX(paneHeight, [form height] + paneInset * 2);
    }

  /* The tab strip and border take whatever the theme draws around a pane,
   * so size the tab view from the pane rather than the other way round. */
  CGFloat chromeHeight = NSHeight([tabView frame]) - NSHeight(paneFrame);
  [tabView setFrameSize: NSMakeSize(NSWidth([tabView frame]), paneHeight + chromeHeight)];
  paneFrame = [tabView contentRect];
  for (NSArray *pane in panes)
    {
      NSView *view = pane[1];
      VEDialogLayout *form = pane[2];
      [view setFrame: paneFrame];
      [form moveToTop: NSHeight(paneFrame) - paneInset];

      NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier: pane[0]];
      [item setLabel: pane[0]];
      [item setView: view];
      [tabView addTabViewItem: item];
      [item release];
    }

  VEDialogLayout *layout = [[VEDialogLayout alloc] initWithView: content
                                                            left: METRICS_CONTENT_SIDE_MARGIN
                                                      labelWidth: 0];
  [layout addFullWidthView: tabView];
  [tabView release];

  NSButton *cancelButton = [VEDialogLayout pushButtonWithTitle: @"Cancel"
                                                        target: self
                                                        action: @selector(cancelExportAction:)];
  [cancelButton setKeyEquivalent: @"\e"];
  NSButton *exportButton = [VEDialogLayout pushButtonWithTitle: @"Export"
                                                        target: self
                                                        action: @selector(startExport:)];
  [exportButton setKeyEquivalent: @"\r"];

  [layout finishInWindow: _exportWindow buttons: @[exportButton, cancelButton]];
  [layout release];

  [self applyPreset: _selectedPreset];
}

- (void)cancelExportAction:(id)sender
{
  (void)sender;
  [_exportWindow close];
}

- (void)buildProgressWindow
{
  const CGFloat contentWidth = METRICS_WIN_MIN_WIDTH;
  const CGFloat innerWidth = contentWidth - METRICS_CONTENT_SIDE_MARGIN * 2;
  const CGFloat halfWidth = floor((innerWidth - METRICS_SPACE_8) / 2);

  _progressWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, contentWidth, 100)
                                              styleMask: (NSTitledWindowMask
                                                         | NSClosableWindowMask)
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
  [_progressWindow setTitle: @"Exporting..."];
  [_progressWindow setDelegate: self];
  [_progressWindow setReleasedWhenClosed: NO];

  NSView *content = _progressWindow.contentView;
  VEDialogLayout *layout = [[VEDialogLayout alloc] initWithView: content
                                                            left: METRICS_CONTENT_SIDE_MARGIN
                                                      labelWidth: 0];

  _progressLabel = [[VEDialogLayout valueLabelWithString: @"Exporting..."
                                                   width: innerWidth] retain];
  [layout addCaption: _progressLabel];

  /* Where the film is being written, so a long export can be left alone
   * and still be found afterwards (SPEC 29). */
  _destinationLabel = [[VEDialogLayout valueLabelWithString: @""
                                                      width: innerWidth] retain];
  [_destinationLabel setFont: [NSFont systemFontOfSize: 10]];
  [layout addCaption: _destinationLabel];

  _progressBar = [[VEDialogLayout progressBarWithWidth: innerWidth] retain];
  [_progressBar setMinValue: 0.0];
  [_progressBar setMaxValue: 100.0];
  [_progressBar setIndeterminate: NO];
  [_progressBar setDoubleValue: 0.0];
  [layout addFullWidthView: _progressBar];

  _elapsedField = [[VEDialogLayout valueLabelWithString: @"Elapsed: 00:00"
                                                  width: halfWidth] retain];
  _etaField = [[VEDialogLayout valueLabelWithString: @"ETA: --:--"
                                              width: halfWidth] retain];
  [_etaField setAlignment: NSRightTextAlignment];
  [layout addRowWithLabel: nil controls: @[_elapsedField, _etaField]];

  _cancelButton = [[VEDialogLayout pushButtonWithTitle: @"Cancel"
                                                target: self
                                                action: @selector(cancelProgress:)] retain];
  [_cancelButton setKeyEquivalent: @"\e"];
  _revealButton = [[VEDialogLayout pushButtonWithTitle: @"Show in Workspace"
                                                target: self
                                                action: @selector(revealOutput:)] retain];
  [_revealButton setEnabled: NO];

  [layout finishInWindow: _progressWindow buttons: @[_cancelButton]];
  [VEDialogLayout placeAlternateButton: _revealButton inView: content];
  [layout release];
}

#pragma mark - NSWindowDelegate

- (BOOL)windowShouldClose:(id)window
{
  /* Closing the progress window mid-export would free its controls while
     the export task keeps posting progress into them. Redirect the user
     to the cancel button instead. */
  if (window == _progressWindow && _exportTask != nil && [_exportTask isRunning])
    {
      NSBeep();
      return NO;
    }
  return YES;
}

#pragma mark - GPU Detection

- (NSString *)detectGpuForTooltip
{
  if ([VEExportTask pathOfExecutable: @"nvidia-smi"] != nil)
    return @"NVIDIA GPU detected - NVENC available";

  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *renderDevs = [fm contentsOfDirectoryAtPath: @"/dev/dri" error: nil];
  for (NSString *entry in renderDevs)
    {
      if ([entry hasPrefix: @"renderD"])
        return @"Intel GPU detected - VAAPI available";
    }
  return nil;
}

- (void)updateGpuRadioStates
{
  [_gpuRadioVAAPI setEnabled: [VEExportTask vaapiAvailable]];
  [_gpuRadioNVENC setEnabled: [VEExportTask nvencAvailable]];
}

- (void)gpuRadioChanged:(id)sender
{
  /* Separate radio buttons are not grouped automatically, so keep exactly
   * one of them selected. */
  for (NSButton *radio in @[_gpuRadioNone, _gpuRadioAuto, _gpuRadioVAAPI, _gpuRadioNVENC])
    [radio setState: radio == sender ? NSOnState : NSOffState];
}

- (void)audioOnlyToggled:(id)sender
{
  NSButton *checkbox = sender;
  BOOL audioOnly = (checkbox.state == NSOnState);
  [_widthField setEnabled: !audioOnly];
  [_heightField setEnabled: !audioOnly];
  [_fpsField setEnabled: !audioOnly];
}

- (void)watermarkToggled:(id)sender
{
  NSButton *checkbox = sender;
  BOOL enabled = (checkbox.state == NSOnState);
  [_watermarkTextField setEnabled: enabled];
  [_watermarkBrowseButton setEnabled: enabled];
  [_watermarkPositionPopup setEnabled: enabled];
  [_watermarkOpacitySlider setEnabled: enabled];
}

- (void)chaptersToggled:(id)sender
{
  (void)sender;
}

- (void)watermarkBrowseImage:(id)sender
{
  (void)sender;
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle: @"Select Watermark Image"];
#if defined(__APPLE__) && __MAC_OS_X_VERSION_MAX_ALLOWED >= 110000
  [panel setAllowedContentTypes: @[[UTType image]]];
#else
  [panel setAllowedFileTypes: @[@"public.image"]];
#endif
  [panel beginSheetModalForWindow: _exportWindow completionHandler: ^(NSModalResponse result) {
    if (result == NSOKButton)
      {
        NSURL *url = panel.URL;
        [_watermarkTextField setStringValue: url.path];
      }
  }];
}

- (void)videoBitrateChanged:(id)sender
{
  (void)sender;
  NSInteger value = (NSInteger)_videoBitrateSlider.doubleValue;
  [_videoBitrateLabel setStringValue: [NSString stringWithFormat: @"%ld kbps", (long)value]];
}

- (void)gopSizeChanged:(id)sender
{
  (void)sender;
  NSInteger value = (NSInteger)_gopSlider.doubleValue;
  [_gopLabel setStringValue: [NSString stringWithFormat: @"%ld sec", (long)value]];
}

@end
