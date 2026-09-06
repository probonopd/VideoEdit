/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ExportPanel.h"

#import "VEExportTask.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEMediaEngine.h"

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
  [panel setNameFieldStringValue: @"export.mp4"];

  [panel beginSheetModalForWindow: _exportWindow completionHandler: nil];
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

  _outputURL = [NSURL fileURLWithPath: path];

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

  NSDictionary *settings = @{
    VEExportWidthKey: @(width),
    VEExportHeightKey: @(height),
    VEExportFPSKey: @(fps),
    VEExportFormatKey: format
  };

  [_exportWindow close];
  [self showProgressPanel];

  [self beginExportWithSettings: settings];
}

- (void)beginExportWithSettings:(NSDictionary *)settings
{
  if (_project == nil || _project.timeline == nil)
    {
      [self exportDidFailWithMessage: @"No project to export."];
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
      [self exportDidFailWithMessage: error.localizedDescription];
      return;
    }

  [_progressLabel setStringValue: @"Export Complete!"];
  [_progressBar setDoubleValue: 100.0];
  [_cancelButton setTitle: @"Close"];
  [_revealButton setEnabled: YES];
}

- (void)exportDidFailWithMessage:(NSString *)message
{
  [_progressTimer invalidate];
  _progressTimer = nil;

  NSAlert *alert = [NSAlert alertWithMessageText: @"Export Failed"
                                   defaultButton: @"OK"
                                 alternateButton: nil
                                     otherButton: nil
                       informativeTextWithFormat: @"%@", message];
  [_progressWindow close];
  [alert beginSheetModalForWindow: nil completionHandler: nil];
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
  NSRect frame = NSMakeRect(0, 0, 480, 360);
  _exportWindow = [[NSWindow alloc] initWithContentRect: frame
                                             styleMask: (NSTitledWindowMask
                                                        | NSClosableWindowMask
                                                        | NSMiniaturizableWindowMask)
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
  [_exportWindow setTitle: @"Export Movie"];
  [_exportWindow setDelegate: self];

  NSView *content = _exportWindow.contentView;
  CGFloat y = 320;
  CGFloat labelX = 20;
  CGFloat fieldX = 150;
  CGFloat fieldW = 300;
  CGFloat rowH = 24;
  CGFloat gap = 8;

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

  _outputPathField = [[NSTextField alloc] initWithFrame: NSMakeRect(fieldX, y, fieldW - 80, rowH)];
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

  y -= 40;

  NSButton *exportBtn = [[NSButton alloc] initWithFrame: NSMakeRect(380 - 80, 20, 80, 32)];
  [exportBtn setTitle: @"Export"];
  [exportBtn setButtonType: NSMomentaryLightButton];
  [exportBtn setBezelStyle: NSRoundedBezelStyle];
  [exportBtn setTarget: self];
  [exportBtn setAction: @selector(startExport:)];
  [content addSubview: exportBtn];
  [exportBtn release];

  NSButton *cancelBtn = [[NSButton alloc] initWithFrame: NSMakeRect(280 - 80, 20, 80, 32)];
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

  NSView *content = _progressWindow.contentView;
  CGFloat y = 120;

  _progressLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(20, y, 360, 20)];
  [_progressLabel setStringValue: @"Exporting..."];
  [_progressLabel setEditable: NO];
  [_progressLabel setBordered: NO];
  [_progressLabel setDrawsBackground: NO];
  [content addSubview: _progressLabel];

  y -= 30;

  _progressBar = [[NSProgressIndicator alloc] initWithFrame: NSMakeRect(20, y, 360, 20)];
  [_progressBar setMinValue: 0.0];
  [_progressBar setMaxValue: 100.0];
  [_progressBar setIndeterminate: NO];
  [_progressBar setDoubleValue: 0.0];
  [content addSubview: _progressBar];

  y -= 24;

  _elapsedField = [[NSTextField alloc] initWithFrame: NSMakeRect(20, y, 170, 20)];
  [_elapsedField setStringValue: @"Elapsed: 00:00"];
  [_elapsedField setEditable: NO];
  [_elapsedField setBordered: NO];
  [_elapsedField setDrawsBackground: NO];
  [content addSubview: _elapsedField];

  _etaField = [[NSTextField alloc] initWithFrame: NSMakeRect(200, y, 170, 20)];
  [_etaField setStringValue: @"ETA: --:--"];
  [_etaField setEditable: NO];
  [_etaField setBordered: NO];
  [_etaField setDrawsBackground: NO];
  [content addSubview: _etaField];

  y -= 36;

  _revealButton = [[NSButton alloc] initWithFrame: NSMakeRect(200, y, 170, 28)];
  [_revealButton setTitle: @"Reveal in Finder"];
  [_revealButton setTarget: self];
  [_revealButton setAction: @selector(revealOutput:)];
  [_revealButton setEnabled: NO];
  [content addSubview: _revealButton];

  _cancelButton = [[NSButton alloc] initWithFrame: NSMakeRect(20, y, 100, 28)];
  [_cancelButton setTitle: @"Cancel"];
  [_cancelButton setTarget: self];
  [_cancelButton setAction: @selector(cancelProgress:)];
  [content addSubview: _cancelButton];
}

#pragma mark - NSWindowDelegate

- (BOOL)windowShouldClose:(id)window
{
  (void)window;
  return YES;
}

@end
