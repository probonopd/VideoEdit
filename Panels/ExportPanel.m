/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ExportPanel.h"

#import <objc/runtime.h>

#import "AppearanceMetrics.h"

#import "VEExportTask.h"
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
@property (nonatomic, retain) NSButton *advancedCheckbox;
@property (nonatomic, retain) NSView *advancedContainer;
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
@property (nonatomic, retain) NSTextField *watermarkOpacityLabel;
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
  [_advancedCheckbox release];
  [_advancedContainer release];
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
  [_watermarkOpacityLabel release];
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

  if (_engine != nil)
    {
      NSError *error = nil;
      [_engine synchronizeWithProject: _project error: &error];
    }

  NSString *xmlString = nil;
  if (_engine != nil)
    xmlString = [_engine mltXMLString];
  if (xmlString == nil)
    xmlString = @"<?xml version=\"1.0\"?>\n<mlt/>";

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

  NSString *techDetails = error.localizedRecoverySuggestion;
  BOOL hasDetails = (techDetails.length > 0);

  NSRect sheetFrame = NSMakeRect(0, 0, 420, hasDetails ? 200 : 150);
  NSPanel *sheet = [[NSPanel alloc] initWithContentRect: sheetFrame
                                             styleMask: (NSTitledWindowMask
                                                        | NSClosableWindowMask
                                                        | NSUtilityWindowMask)
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
  [sheet setTitle: @"Export Failed"];
  [sheet setFloatingPanel: YES];

  NSView *content = sheet.contentView;

  CGFloat y = sheetFrame.size.height - METRICS_CONTENT_TOP_MARGIN - 30;
  NSTextField *msgLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, 372, 30)];
  [msgLabel setStringValue: error.localizedDescription ?: @"An unknown error occurred."];
  [msgLabel setEditable: NO];
  [msgLabel setBordered: NO];
  [msgLabel setDrawsBackground: NO];
  [content addSubview: msgLabel];
  [msgLabel release];

  y -= 30;

  NSScrollView *detailsScrollView = nil;
  NSButton *toggleButton = nil;

  if (hasDetails)
    {
      toggleButton = [[NSButton alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, 200, METRICS_RADIO_BUTTON_SIZE)];
      [toggleButton setButtonType: NSSwitchButton];
      [toggleButton setTitle: @"Show Technical Details"];
      [toggleButton setState: NSOffState];
      [content addSubview: toggleButton];
      [toggleButton release];

      y -= 90;

      detailsScrollView = [[NSScrollView alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, 372, 80)];
      [detailsScrollView setHasVerticalScroller: YES];
      [detailsScrollView setHasHorizontalScroller: NO];
      [detailsScrollView setAutohidesScrollers: YES];
      [detailsScrollView setBorderType: NSBezelBorder];
      [detailsScrollView setHidden: YES];
      [content addSubview: detailsScrollView];

      NSTextView *textView = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 352, 80)];
      [textView setEditable: NO];
      [textView setSelectable: YES];
      [textView setString: techDetails];
      [textView setFont: [NSFont userFixedPitchFontOfSize: 11]];
      [textView setTextColor: [NSColor secondaryLabelColor]];
      [[textView textContainer] setContainerSize: NSMakeSize(352, CGFLOAT_MAX)];
      [[textView textContainer] setWidthTracksTextView: YES];
      [detailsScrollView setDocumentView: textView];
      [textView release];

      [detailsScrollView release];
    }

  y -= 30;

  NSButton *okButton = [[NSButton alloc] initWithFrame: NSMakeRect(420 - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH, y, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT + 8)];
  [okButton setTitle: @"OK"];
  [okButton setButtonType: NSMomentaryLightButton];
  [okButton setBezelStyle: NSRoundedBezelStyle];
  [okButton setTarget: self];
  [okButton setAction: @selector(dismissErrorSheet:)];
  [content addSubview: okButton];
  [okButton release];

  if (toggleButton != nil)
    {
      [toggleButton setTarget: self];
      [toggleButton setAction: @selector(toggleTechnicalDetails:)];
    }

  objc_setAssociatedObject(sheet, "detailsScrollView", detailsScrollView, OBJC_ASSOCIATION_RETAIN);
  objc_setAssociatedObject(sheet, "toggleButton", toggleButton, OBJC_ASSOCIATION_RETAIN);
  objc_setAssociatedObject(sheet, "sheetFrameNormal", [NSValue valueWithRect: sheetFrame], OBJC_ASSOCIATION_RETAIN);

  NSRect expandedFrame = sheetFrame;
  expandedFrame.size.height += 100;
  objc_setAssociatedObject(sheet, "sheetFrameExpanded", [NSValue valueWithRect: expandedFrame], OBJC_ASSOCIATION_RETAIN);

  [sheet center];
  [sheet makeKeyAndOrderFront: nil];
}

- (void)toggleTechnicalDetails:(id)sender
{
  NSButton *button = sender;
  NSView *contentView = [button superview];

  NSScrollView *scrollView = nil;
  for (NSView *subview in contentView.subviews)
    {
      if ([subview isKindOfClass: [NSScrollView class]])
        {
          scrollView = (NSScrollView *)subview;
          break;
        }
    }

  if (scrollView == nil)
    return;

  NSPanel *sheet = (NSPanel *)[contentView window];
  BOOL currentlyHidden = [scrollView isHidden];
  [scrollView setHidden: !currentlyHidden];

  NSRect newFrame;
  if (currentlyHidden)
    {
      NSValue *expandedValue = objc_getAssociatedObject(sheet, "sheetFrameExpanded");
      newFrame = [expandedValue rectValue];
    }
  else
    {
      NSValue *normalValue = objc_getAssociatedObject(sheet, "sheetFrameNormal");
      newFrame = [normalValue rectValue];
    }

  [sheet setFrame: newFrame display: YES animate: YES];
}

- (void)dismissErrorSheet:(id)sender
{
  NSView *contentView = [sender superview];
  NSWindow *window = [contentView window];
  [window close];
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
  NSRect frame = NSMakeRect(0, 0, 480, 520);
  _exportWindow = [[NSWindow alloc] initWithContentRect: frame
                                             styleMask: (NSTitledWindowMask
                                                        | NSClosableWindowMask
                                                        | NSMiniaturizableWindowMask)
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
  [_exportWindow setTitle: @"Export Movie"];
  [_exportWindow setDelegate: self];
  [_exportWindow setReleasedWhenClosed: NO];

  NSView *content = _exportWindow.contentView;
  CGFloat contentH = NSHeight([content bounds]);
  CGFloat y = contentH - METRICS_CONTENT_TOP_MARGIN - METRICS_TEXT_INPUT_FIELD_HEIGHT;
  CGFloat labelX = METRICS_CONTENT_SIDE_MARGIN;
  CGFloat fieldX = 138;
  CGFloat fieldW = 318;
  CGFloat rowH = METRICS_TEXT_INPUT_FIELD_HEIGHT;
  CGFloat gap = METRICS_SPACE_8;

  NSTextField *label = [[NSTextField alloc] initWithFrame: NSMakeRect(labelX, y, 120, rowH)];
  [label setStringValue: @"Preset:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _presetPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(fieldX, y, fieldW, rowH)];
  [_presetPopup addItemsWithTitles: @[kExportPresetWeb, kExportPresetHD, kExportPresetFullHD, kExportPreset4K, kExportPresetCustom]];
  [_presetPopup selectItemAtIndex: _selectedPreset];
  [_presetPopup setTarget: self];
  [_presetPopup setAction: @selector(presetChanged:)];
  [content addSubview: _presetPopup];

  y -= rowH + gap;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(labelX, y, 120, rowH)];
  [label setStringValue: @"Output Path:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _outputPathField = [[NSTextField alloc] initWithFrame: NSMakeRect(fieldX, y, fieldW - 70, rowH)];
  [_outputPathField setPlaceholderString: @"/path/to/export.mp4"];
  [content addSubview: _outputPathField];

  NSButton *browseBtn = [[NSButton alloc] initWithFrame: NSMakeRect(fieldX + fieldW - 70, y, 70, rowH)];
  [browseBtn setTitle: @"Browse..."];
  [browseBtn setTarget: self];
  [browseBtn setAction: @selector(browseOutputPath:)];
  [content addSubview: browseBtn];
  [browseBtn release];

  y -= rowH + gap;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(labelX, y, 120, rowH)];
  [label setStringValue: @"Format:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _formatPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(fieldX, y, fieldW, rowH)];
  [_formatPopup addItemsWithTitles: @[@"MP4", @"WebM", @"QuickTime MOV", @"Matroska MKV"]];
  [_formatPopup selectItemAtIndex: 0];
  [content addSubview: _formatPopup];

  y -= rowH + gap + 10;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(labelX, y, 120, rowH)];
  [label setStringValue: @"Resolution:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _widthField = [[NSTextField alloc] initWithFrame: NSMakeRect(fieldX, y, 80, rowH)];
  [_widthField setStringValue: @"1920"];
  [content addSubview: _widthField];

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(fieldX + 90, y, 20, rowH)];
  [label setStringValue: @"x"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _heightField = [[NSTextField alloc] initWithFrame: NSMakeRect(fieldX + 110, y, 80, rowH)];
  [_heightField setStringValue: @"1080"];
  [content addSubview: _heightField];

  y -= rowH + gap;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(labelX, y, 120, rowH)];
  [label setStringValue: @"Frame Rate:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _fpsField = [[NSTextField alloc] initWithFrame: NSMakeRect(fieldX, y, 80, rowH)];
  [_fpsField setStringValue: @"30"];
  [content addSubview: _fpsField];

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(fieldX + 90, y, 60, rowH)];
  [label setStringValue: @"fps"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  y -= rowH + gap + 10;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(labelX, y, 120, rowH)];
  [label setStringValue: @"GPU Acceleration:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  NSString *detectedGpuInfo = [self detectGpuForTooltip];
  NSString *tooltip = detectedGpuInfo ?: @"No GPU detected";

  _gpuRadioNone = [[NSButton alloc] initWithFrame: NSMakeRect(fieldX, y, 80, rowH)];
  [_gpuRadioNone setButtonType: NSRadioButton];
  [_gpuRadioNone setTitle: @"None"];
  [_gpuRadioNone setState: NSOffState];
  [_gpuRadioNone setTarget: self];
  [_gpuRadioNone setAction: @selector(gpuRadioChanged:)];
  [content addSubview: _gpuRadioNone];

  _gpuRadioAuto = [[NSButton alloc] initWithFrame: NSMakeRect(fieldX + 90, y, 70, rowH)];
  [_gpuRadioAuto setButtonType: NSRadioButton];
  [_gpuRadioAuto setTitle: @"Auto"];
  [_gpuRadioAuto setState: NSOnState];
  [_gpuRadioAuto setToolTip: tooltip];
  [_gpuRadioAuto setTarget: self];
  [_gpuRadioAuto setAction: @selector(gpuRadioChanged:)];
  [content addSubview: _gpuRadioAuto];

  _gpuRadioVAAPI = [[NSButton alloc] initWithFrame: NSMakeRect(fieldX + 170, y, 80, rowH)];
  [_gpuRadioVAAPI setButtonType: NSRadioButton];
  [_gpuRadioVAAPI setTitle: @"VAAPI"];
  [_gpuRadioVAAPI setToolTip: @"Intel VAAPI (via iHD driver)"];
  [_gpuRadioVAAPI setTarget: self];
  [_gpuRadioVAAPI setAction: @selector(gpuRadioChanged:)];
  [content addSubview: _gpuRadioVAAPI];

  _gpuRadioNVENC = [[NSButton alloc] initWithFrame: NSMakeRect(fieldX + 260, y, 90, rowH)];
  [_gpuRadioNVENC setButtonType: NSRadioButton];
  [_gpuRadioNVENC setTitle: @"NVENC"];
  [_gpuRadioNVENC setToolTip: @"NVIDIA NVENC"];
  [_gpuRadioNVENC setTarget: self];
  [_gpuRadioNVENC setAction: @selector(gpuRadioChanged:)];
  [content addSubview: _gpuRadioNVENC];

  [self updateGpuRadioStates];

  y -= rowH + 10;

  _audioOnlyCheckbox = [[NSButton alloc] initWithFrame: NSMakeRect(labelX, y, 200, rowH)];
  [_audioOnlyCheckbox setButtonType: NSSwitchButton];
  [_audioOnlyCheckbox setTitle: @"Audio Only"];
  [_audioOnlyCheckbox setState: NSOffState];
  [_audioOnlyCheckbox setTarget: self];
  [_audioOnlyCheckbox setAction: @selector(audioOnlyToggled:)];
  [content addSubview: _audioOnlyCheckbox];

  y -= rowH + 10;

  _chaptersCheckbox = [[NSButton alloc] initWithFrame: NSMakeRect(labelX, y, 200, rowH)];
  [_chaptersCheckbox setButtonType: NSSwitchButton];
  [_chaptersCheckbox setTitle: @"Include Chapter Markers"];
  [_chaptersCheckbox setState: NSOffState];
  [_chaptersCheckbox setTarget: self];
  [_chaptersCheckbox setAction: @selector(chaptersToggled:)];
  [content addSubview: _chaptersCheckbox];

  y -= rowH + 10;

  _watermarkCheckbox = [[NSButton alloc] initWithFrame: NSMakeRect(labelX, y, 200, rowH)];
  [_watermarkCheckbox setButtonType: NSSwitchButton];
  [_watermarkCheckbox setTitle: @"Watermark"];
  [_watermarkCheckbox setState: NSOffState];
  [_watermarkCheckbox setTarget: self];
  [_watermarkCheckbox setAction: @selector(watermarkToggled:)];
  [content addSubview: _watermarkCheckbox];

  y -= rowH + gap;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(labelX, y, 120, rowH)];
  [label setStringValue: @"Watermark Text:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _watermarkTextField = [[NSTextField alloc] initWithFrame: NSMakeRect(fieldX, y, fieldW - 90, rowH)];
  [_watermarkTextField setPlaceholderString: @"Enter watermark text"];
  [_watermarkTextField setEnabled: NO];
  [content addSubview: _watermarkTextField];

  _watermarkBrowseButton = [[NSButton alloc] initWithFrame: NSMakeRect(fieldX + fieldW - 80, y, 70, rowH)];
  [_watermarkBrowseButton setTitle: @"Browse..."];
  [_watermarkBrowseButton setTarget: self];
  [_watermarkBrowseButton setAction: @selector(watermarkBrowseImage:)];
  [_watermarkBrowseButton setEnabled: NO];
  [content addSubview: _watermarkBrowseButton];

  y -= rowH + gap;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(labelX, y, 120, rowH)];
  [label setStringValue: @"Position:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [content addSubview: label];
  [label release];

  _watermarkPositionPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(fieldX, y, 150, rowH)];
  [_watermarkPositionPopup addItemsWithTitles: @[@"Top Left", @"Top Right", @"Bottom Left", @"Bottom Right", @"Center"]];
  [_watermarkPositionPopup selectItemAtIndex: 3];
  [_watermarkPositionPopup setEnabled: NO];
  [content addSubview: _watermarkPositionPopup];

  _watermarkOpacityLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(fieldX + 160, y, 60, rowH)];
  [_watermarkOpacityLabel setStringValue: @"Opacity:"];
  [_watermarkOpacityLabel setEditable: NO];
  [_watermarkOpacityLabel setBordered: NO];
  [content addSubview: _watermarkOpacityLabel];

  _watermarkOpacitySlider = [[NSSlider alloc] initWithFrame: NSMakeRect(fieldX + 220, y, 100, rowH)];
  [_watermarkOpacitySlider setMinValue: 0.1];
  [_watermarkOpacitySlider setMaxValue: 1.0];
  [_watermarkOpacitySlider setDoubleValue: 0.7];
  [_watermarkOpacitySlider setEnabled: NO];
  [content addSubview: _watermarkOpacitySlider];

  y -= rowH + 10;

  _advancedCheckbox = [[NSButton alloc] initWithFrame: NSMakeRect(labelX, y, 200, rowH)];
  [_advancedCheckbox setButtonType: NSSwitchButton];
  [_advancedCheckbox setTitle: @"Advanced"];
  [_advancedCheckbox setState: NSOffState];
  [_advancedCheckbox setTarget: self];
  [_advancedCheckbox setAction: @selector(toggleAdvancedSettings:)];
  [content addSubview: _advancedCheckbox];

  _advancedContainer = [[NSView alloc] initWithFrame: NSMakeRect(labelX, METRICS_CONTENT_BOTTOM_MARGIN, fieldW, 180)];
  [_advancedContainer setHidden: YES];
  [content addSubview: _advancedContainer];

  CGFloat ay = 150;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(0, ay, 120, rowH)];
  [label setStringValue: @"Codec:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [_advancedContainer addSubview: label];
  [label release];

  _codecPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(120, ay, 200, rowH)];
  [_codecPopup addItemsWithTitles: @[@"H.264", @"H.265/HEVC", @"VP9", @"AV1"]];
  [_codecPopup selectItemAtIndex: 0];
  [_advancedContainer addSubview: _codecPopup];

  ay -= rowH + gap;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(0, ay, 120, rowH)];
  [label setStringValue: @"Video Bitrate:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [_advancedContainer addSubview: label];
  [label release];

  _videoBitrateSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(120, ay, 200, rowH)];
  [_videoBitrateSlider setMinValue: 1000];
  [_videoBitrateSlider setMaxValue: 20000];
  [_videoBitrateSlider setDoubleValue: 8000];
  [_videoBitrateSlider setTarget: self];
  [_videoBitrateSlider setAction: @selector(videoBitrateChanged:)];
  [_advancedContainer addSubview: _videoBitrateSlider];

  _videoBitrateLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(330, ay, 100, rowH)];
  [_videoBitrateLabel setStringValue: @"8000 kbps"];
  [_videoBitrateLabel setEditable: NO];
  [_videoBitrateLabel setBordered: NO];
  [_advancedContainer addSubview: _videoBitrateLabel];

  ay -= rowH + gap;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(0, ay, 120, rowH)];
  [label setStringValue: @"Audio Bitrate:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [_advancedContainer addSubview: label];
  [label release];

  _audioBitratePopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(120, ay, 200, rowH)];
  [_audioBitratePopup addItemsWithTitles: @[@"128 kbps", @"192 kbps", @"256 kbps", @"320 kbps"]];
  [_audioBitratePopup selectItemAtIndex: 1];
  [_advancedContainer addSubview: _audioBitratePopup];

  ay -= rowH + gap;

  label = [[NSTextField alloc] initWithFrame: NSMakeRect(0, ay, 120, rowH)];
  [label setStringValue: @"GOP Size:"];
  [label setEditable: NO];
  [label setBordered: NO];
  [_advancedContainer addSubview: label];
  [label release];

  _gopSlider = [[NSSlider alloc] initWithFrame: NSMakeRect(120, ay, 200, rowH)];
  [_gopSlider setMinValue: 1];
  [_gopSlider setMaxValue: 30];
  [_gopSlider setDoubleValue: 12];
  [_gopSlider setTarget: self];
  [_gopSlider setAction: @selector(gopSizeChanged:)];
  [_advancedContainer addSubview: _gopSlider];

  _gopLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(330, ay, 100, rowH)];
  [_gopLabel setStringValue: @"12 sec"];
  [_gopLabel setEditable: NO];
  [_gopLabel setBordered: NO];
  [_advancedContainer addSubview: _gopLabel];

  y -= rowH + 10;

  NSButton *exportBtn = [[NSButton alloc] initWithFrame: NSMakeRect(376, METRICS_CONTENT_BOTTOM_MARGIN, 80, METRICS_BUTTON_HEIGHT + 12)];
  [exportBtn setTitle: @"Export"];
  [exportBtn setButtonType: NSMomentaryLightButton];
  [exportBtn setBezelStyle: NSRoundedBezelStyle];
  [exportBtn setTarget: self];
  [exportBtn setAction: @selector(startExport:)];
  [content addSubview: exportBtn];
  [exportBtn release];

  NSButton *cancelBtn = [[NSButton alloc] initWithFrame: NSMakeRect(284, METRICS_CONTENT_BOTTOM_MARGIN, 80, METRICS_BUTTON_HEIGHT + 12)];
  [cancelBtn setTitle: @"Cancel"];
  [cancelBtn setButtonType: NSMomentaryLightButton];
  [cancelBtn setBezelStyle: NSRoundedBezelStyle];
  [cancelBtn setTarget: self];
  [cancelBtn setAction: @selector(cancelExportAction:)];
  [content addSubview: cancelBtn];
  [cancelBtn release];

  [self applyPreset: _selectedPreset];
}

- (void)cancelExportAction:(id)sender
{
  (void)sender;
  [_exportWindow close];
}

- (void)buildProgressWindow
{
  NSRect frame = NSMakeRect(0, 0, 400, 160);
  _progressWindow = [[NSWindow alloc] initWithContentRect: frame
                                              styleMask: (NSTitledWindowMask
                                                         | NSClosableWindowMask)
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
  [_progressWindow setTitle: @"Exporting..."];
  [_progressWindow setDelegate: self];
  [_progressWindow setReleasedWhenClosed: NO];

  NSView *content = _progressWindow.contentView;
  CGFloat y = 160 - METRICS_CONTENT_TOP_MARGIN - METRICS_TEXT_INPUT_FIELD_HEIGHT;

  _progressLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, 352, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_progressLabel setStringValue: @"Exporting..."];
  [_progressLabel setEditable: NO];
  [_progressLabel setBordered: NO];
  [_progressLabel setDrawsBackground: NO];
  [content addSubview: _progressLabel];

  y -= METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_8;

  _progressBar = [[NSProgressIndicator alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, 352, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_progressBar setMinValue: 0.0];
  [_progressBar setMaxValue: 100.0];
  [_progressBar setIndeterminate: NO];
  [_progressBar setDoubleValue: 0.0];
  [content addSubview: _progressBar];

  y -= METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_8;

  _elapsedField = [[NSTextField alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, 170, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_elapsedField setStringValue: @"Elapsed: 00:00"];
  [_elapsedField setEditable: NO];
  [_elapsedField setBordered: NO];
  [_elapsedField setDrawsBackground: NO];
  [content addSubview: _elapsedField];

  _etaField = [[NSTextField alloc] initWithFrame: NSMakeRect(200, y, 176, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_etaField setStringValue: @"ETA: --:--"];
  [_etaField setEditable: NO];
  [_etaField setBordered: NO];
  [_etaField setDrawsBackground: NO];
  [content addSubview: _etaField];

  y -= METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_12;

  _revealButton = [[NSButton alloc] initWithFrame: NSMakeRect(200, METRICS_CONTENT_BOTTOM_MARGIN, 176, METRICS_BUTTON_HEIGHT + 12)];
  [_revealButton setTitle: @"Reveal in Finder"];
  [_revealButton setTarget: self];
  [_revealButton setAction: @selector(revealOutput:)];
  [_revealButton setEnabled: NO];
  [content addSubview: _revealButton];

  _cancelButton = [[NSButton alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, METRICS_CONTENT_BOTTOM_MARGIN, 100, METRICS_BUTTON_HEIGHT + 12)];
  [_cancelButton setTitle: @"Cancel"];
  [_cancelButton setTarget: self];
  [_cancelButton setAction: @selector(cancelProgress:)];
  [content addSubview: _cancelButton];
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
  BOOL vaapiAvailable = [VEExportTask vaapiAvailable];
  BOOL nvencAvailable = [VEExportTask nvencAvailable];

  [_gpuRadioVAAPI setEnabled: vaapiAvailable];
  [_gpuRadioNVENC setEnabled: nvencAvailable];

  if (!vaapiAvailable && !nvencAvailable)
    {
      [_gpuRadioAuto setTitle: @"Auto (none)"];
    }
  else
    {
      [_gpuRadioAuto setTitle: @"Auto"];
    }
}

- (void)gpuRadioChanged:(id)sender
{
  (void)sender;
}

- (void)toggleAdvancedSettings:(id)sender
{
  NSButton *checkbox = sender;
  BOOL showAdvanced = (checkbox.state == NSOnState);
  [_advancedContainer setHidden: !showAdvanced];

  NSRect frame = [_exportWindow frame];
  CGFloat delta = showAdvanced ? 160 : -160;
  frame.size.height += delta;
  frame.origin.y -= delta;
  [_exportWindow setFrame: frame display: YES animate: YES];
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
