/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ExportPanel.h"

#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"
#import "VENumberText.h"
#import "VEErrorPanel.h"
#import "VEExportFinisher.h"
#import "VEExportSettings.h"
#import "VEExportTask.h"
#import "VEFilmExport.h"
#import "VEMediaEngine.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "TimelineController.h"
#import "VideoDocument.h"
#import "VEBuildOptions.h"
#if VE_UPLOAD
#import "VEUploadCoordinator.h"
#import "VEUploadErrors.h"
#endif

/* A cancel of an export that ran longer than this is asked about. */
static const NSTimeInterval kLongExportSeconds = 30.0;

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
/* The export that is running, or nil. */
@property (nonatomic, retain) VEFilmExport *filmExport;
@property (nonatomic, assign) NSInteger selectedPreset;
@property (nonatomic, retain) NSURL *outputURL;
/* A name the save dialog has already asked about. */
@property (nonatomic, copy) NSString *confirmedPath;
@property (nonatomic, retain) NSTextField *explanationLabel;
@property (nonatomic, retain) NSTextField *summaryLabel;
@property (nonatomic, retain) NSTextField *estimateLabel;
@property (nonatomic, retain) NSButton *settingsButton;
@property (nonatomic, retain) NSTabView *settingsTabs;
@property (nonatomic, assign) CGFloat settingsHeight;
@property (nonatomic, retain) NSButton *playButton;
@property (nonatomic, retain) NSTimer *progressTimer;
@property (nonatomic, retain) NSDate *exportStartDate;
@property (nonatomic, retain) NSButton *gpuRadioNone;
@property (nonatomic, retain) NSButton *gpuRadioAuto;
@property (nonatomic, retain) NSButton *gpuRadioVAAPI;
@property (nonatomic, retain) NSButton *gpuRadioNVENC;
@property (nonatomic, retain) NSPopUpButton *codecPopup;
@property (nonatomic, retain) NSTextField *videoBitrateField;
@property (nonatomic, retain) NSPopUpButton *audioBitratePopup;
@property (nonatomic, retain) NSSlider *gopSlider;
@property (nonatomic, retain) NSTextField *gopLabel;
@property (nonatomic, retain) NSButton *watermarkCheckbox;
@property (nonatomic, retain) NSTextField *watermarkTextField;
@property (nonatomic, retain) NSPopUpButton *watermarkPositionPopup;
@property (nonatomic, retain) NSSlider *watermarkOpacitySlider;
@property (nonatomic, retain) NSButton *watermarkBrowseButton;
@property (nonatomic, retain) NSButton *chaptersCheckbox;
@property (nonatomic, assign) BOOL chaptersOffered;
/* The purpose, by the user, for this film. */
@property (nonatomic, assign) BOOL purposeIsChosen;
#if VE_UPLOAD
/* "Then upload" beside the file, and the same after an export. */
@property (nonatomic, retain) NSButton *uploadCheckbox;
@property (nonatomic, retain) NSButton *uploadButton;
#endif

@end

@implementation ExportPanel

+ (instancetype)sharedPanel
{
  static ExportPanel *shared = nil;
  if (shared == nil)
    shared = [[ExportPanel alloc] init];
  return shared;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_project release];
  [_suggestedName release];
  [_confirmedPath release];
  [_explanationLabel release];
  [_summaryLabel release];
  [_estimateLabel release];
  [_settingsButton release];
  [_settingsTabs release];
  [_playButton release];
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
  [_filmExport release];
  [_outputURL release];
  [_progressTimer invalidate];
  [_progressTimer release];
  [_exportStartDate release];
  [_gpuRadioNone release];
  [_gpuRadioAuto release];
  [_gpuRadioVAAPI release];
  [_gpuRadioNVENC release];
  [_codecPopup release];
  [_videoBitrateField release];
  [_audioBitratePopup release];
  [_gopSlider release];
  [_gopLabel release];
  [_watermarkCheckbox release];
  [_watermarkTextField release];
  [_watermarkPositionPopup release];
  [_watermarkOpacitySlider release];
  [_watermarkBrowseButton release];
  [_chaptersCheckbox release];
#if VE_UPLOAD
  [_uploadCheckbox release];
  [_uploadButton release];
#endif
  [super dealloc];
}

#pragma mark - Public API

/* The container format chosen in the settings. */
- (NSString *)selectedFormat
{
  switch ([_formatPopup indexOfSelectedItem])
    {
      case 1: return VEExportFormatWebM;
      case 2: return VEExportFormatMOV;
      case 3: return VEExportFormatMKV;
      default: return VEExportFormatMP4;
    }
}

/* What the controls say. */
- (VEExportSettings *)settings
{
  VEExportSettings *settings = [[VEExportSettings new] autorelease];
  settings.purpose = _selectedPreset;
  settings.format = [self selectedFormat];
  settings.codec = [self selectedCodec];
  settings.width = [_widthField integerValue];
  settings.height = [_heightField integerValue];
  settings.fps = [self frameRate];
  settings.videoKbps = [_videoBitrateField integerValue];
  settings.audioKbps = [self soundKbps];
  settings.gopSeconds = (NSInteger)[_gopSlider doubleValue];
  settings.includesChapters = [_chaptersCheckbox state] == NSOnState;
  settings.gpuType = VEExportGpuTypeNone;
  if ([_gpuRadioAuto state] == NSOnState)
    settings.gpuType = VEExportGpuTypeAuto;
  else if ([_gpuRadioVAAPI state] == NSOnState)
    settings.gpuType = VEExportGpuTypeVAAPI;
  else if ([_gpuRadioNVENC state] == NSOnState)
    settings.gpuType = VEExportGpuTypeNVENC;
  if ([_watermarkCheckbox state] == NSOnState)
    settings.watermark = [_watermarkTextField stringValue];
  settings.watermarkPosition = [_watermarkPositionPopup indexOfSelectedItem];
  settings.watermarkOpacity = [_watermarkOpacitySlider doubleValue];
  return settings;
}

- (NSString *)fileExtension
{
  return [[self settings] fileExtension];
}

/* A path the user chose keeps its folder and name; only an extension
 * that names one of the formats is replaced. */
- (void)updatePathExtension
{
  NSString *path = [_outputPathField stringValue];
  NSArray *formats = @[ VEExportFormatMP4, VEExportFormatWebM, VEExportFormatMOV, VEExportFormatMKV,
                        @"m4a", @"png" ];
  if ([path length] == 0
      || ![formats containsObject: [[path pathExtension] lowercaseString]])
    return;
  [_outputPathField setStringValue:
    [[path stringByDeletingPathExtension]
      stringByAppendingPathExtension: [self fileExtension]]];
}

- (void)setProject:(VEProject *)project
{
  if (project == _project)
    return;
  [_project release];
  _project = [project retain];
  _chaptersOffered = NO;
  _purposeIsChosen = NO;
}

/* A film that is mostly a screen recording has to stay sharp; what was
 * chosen for the last film stays for all others. */
- (void)proposePurpose
{
  if ([VEExportSettings isScreenRecording: _project])
    _selectedPreset = VEExportPurposeScreen;
  else if (_selectedPreset == VEExportPurposeScreen)
    _selectedPreset = VEExportPurposeBest;
}

- (void)showExportPanel
{
  /* One export at a time: its progress is what the user is looking for. */
  if ([self isExporting])
    {
      [_progressWindow makeKeyAndOrderFront: nil];
      return;
    }
  if (_exportWindow == nil)
    [self buildExportWindow];
  /* The panel is shared between documents. */
  if (!_purposeIsChosen)
    [self proposePurpose];
  [self applyPurpose: _selectedPreset];

  /* Every export used to start with Browse...: an empty field is filled
   * with the project's name in the Movies folder. */
  if ([[_outputPathField stringValue] length] == 0 && [_suggestedName length] > 0)
    [_outputPathField setStringValue:
      [[[VEExportSettings moviesFolder] stringByAppendingPathComponent: _suggestedName]
        stringByAppendingPathExtension: [self fileExtension]]];

  /* Markers with names are chapters; what the user decides for a project
   * stays until another one is exported. */
  BOOL hasMarkers = [_project.timeline.markers count] > 0;
  BOOL hasNames = [VEExportSettings hasNamedMarkers: _project];
  [_chaptersCheckbox setEnabled: hasMarkers];
  if (!hasNames)
    _chaptersOffered = NO;
  if (!hasMarkers)
    [_chaptersCheckbox setState: NSOffState];
  else if (!_chaptersOffered)
    {
      [_chaptersCheckbox setState: hasNames ? NSOnState : NSOffState];
      _chaptersOffered = hasNames;
    }

  [_exportWindow center];
  [_exportWindow makeKeyAndOrderFront: nil];
}

- (void)showProgressPanel
{
  if (_progressWindow == nil)
    [self buildProgressWindow];

  [_progressBar setDoubleValue: 0.0];
  [_elapsedField setStringValue: _(@"Elapsed: 00:00")];
  [_etaField setStringValue: @""];
  [_progressLabel setStringValue: _(@"Exporting...")];
  [_destinationLabel setStringValue: _outputURL != nil
    ? [_outputURL path] : @""];
  [_cancelButton setTitle: _(@"Cancel")];
  [_cancelButton setKeyEquivalent: @"\e"];
  [_cancelButton setEnabled: YES];
  [_revealButton setEnabled: NO];
  [_playButton setEnabled: NO];
#if VE_UPLOAD
  [_uploadButton setEnabled: NO];
#endif

  [_progressWindow center];
  [_progressWindow makeKeyAndOrderFront: nil];
}

/* From the click on Export until the film has its name. */
- (BOOL)isExporting
{
  return _filmExport != nil;
}

- (void)cancelExport
{
  [_filmExport cancel];
}

#pragma mark - Purposes

- (void)applyPurpose:(NSInteger)purpose
{
  _selectedPreset = purpose;
  [_presetPopup selectItemWithTag: purpose];
  [_explanationLabel setStringValue:
    _([VEExportSettings explanationOfPurpose: purpose])];

  /* Sound and a picture have nothing to set. */
  BOOL hasSettings = purpose != VEExportPurposeSound
                     && purpose != VEExportPurposePicture;
  if (!hasSettings)
    [self showSettings: NO];
  [_settingsButton setEnabled: hasSettings];

  if (_project == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"Export presets need the project to export"];
  if (purpose != VEExportPurposeCustom)
    {
      VEExportSettings *settings =
        [VEExportSettings settingsForPurpose: purpose project: _project];
      [_widthField setStringValue:
        [NSString stringWithFormat: @"%ld", (long)settings.width]];
      [_heightField setStringValue:
        [NSString stringWithFormat: @"%ld", (long)settings.height]];
      [_fpsField setStringValue:
        [VENumberText stringWithFormat: @"%g", settings.fps]];
      [_formatPopup selectItemAtIndex: 0];
      [_codecPopup selectItemAtIndex: 0];
      [_videoBitrateField setStringValue:
        [NSString stringWithFormat: @"%ld", (long)settings.videoKbps]];
      [_audioBitratePopup selectItemAtIndex:
        [[VEExportSettings audioBitrates] indexOfObject:
          @(settings.audioKbps)]];
    }
  [self updatePathExtension];
  [self updateEstimate];
}

- (void)presetChanged:(id)sender
{
  (void)sender;
  NSInteger purpose = [[_presetPopup selectedItem] tag];
  _purposeIsChosen = YES;
  [self applyPurpose: purpose];
  if (purpose == VEExportPurposeCustom)
    [self showSettings: YES];
}

/* A value set by hand is the user's own; a purpose applied when the window
 * opens again must not overwrite it. */
- (void)becomeCustom
{
  _purposeIsChosen = YES;
  _selectedPreset = VEExportPurposeCustom;
  [_presetPopup selectItemWithTag: VEExportPurposeCustom];
  [_explanationLabel setStringValue: 
    _([VEExportSettings explanationOfPurpose: _selectedPreset])];
  [self updateEstimate];
}

- (void)sizeFieldDidChange:(NSNotification *)notification
{
  (void)notification;
  [self becomeCustom];
}

- (void)audioBitrateChanged:(id)sender
{
  (void)sender;
  [self becomeCustom];
}

/* Not every container takes every codec; the other choice follows the one
 * just made, so that what is on screen can always be exported. */
- (void)formatChanged:(id)sender
{
  (void)sender;
  NSString *format = [self selectedFormat];
  VEExportCodec codec = [self selectedCodec];
  if ([format isEqualToString: VEExportFormatWebM]
      && codec != VEExportCodecVP9 && codec != VEExportCodecAV1)
    [_codecPopup selectItemAtIndex: 2];
  else if ([format isEqualToString: VEExportFormatMOV]
           && codec != VEExportCodecH264 && codec != VEExportCodecH265)
    [_codecPopup selectItemAtIndex: 0];
  [self becomeCustom];
  [self updatePathExtension];
}

- (void)codecChanged:(id)sender
{
  (void)sender;
  NSString *format = [self selectedFormat];
  VEExportCodec codec = [self selectedCodec];
  BOOL isOpen = codec == VEExportCodecVP9 || codec == VEExportCodecAV1;
  if ((isOpen && [format isEqualToString: VEExportFormatMOV])
      || (!isOpen && [format isEqualToString: VEExportFormatWebM]))
    [_formatPopup selectItemAtIndex: 0];
  [self becomeCustom];
  [self updatePathExtension];
}

- (VEExportCodec)selectedCodec
{
  switch ([_codecPopup indexOfSelectedItem])
    {
      case 1: return VEExportCodecH265;
      case 2: return VEExportCodecVP9;
      case 3: return VEExportCodecAV1;
      default: return VEExportCodecH264;
    }
}

#pragma mark - Estimate

- (NSInteger)soundKbps
{
  NSInteger index = [_audioBitratePopup indexOfSelectedItem];
  return [[VEExportSettings audioBitrates][index] integerValue];
}

/* In the units the rest of the industry writes them in. */
static NSString *BitrateText(NSInteger kbps)
{
  if (kbps < 1000)
    return [NSString stringWithFormat: @"%ld kbit/s", (long)kbps];
  return [VENumberText stringWithFormat: @"%.3g Mbit/s", kbps / 1000.0];
}

/* What the purpose means in technical terms; always on screen, so that
 * nobody has to open the settings to know what comes out. */
- (void)updateTechnicalSummary
{
  VEProjectSettings *project = _project.settings;
  BOOL isWebM = [[self selectedFormat] isEqualToString: VEExportFormatWebM]
                && _selectedPreset != VEExportPurposeSound;
  NSString *sound = [NSString stringWithFormat: @"%@ %ld kbit/s, %@",
    isWebM ? @"Opus" : @"AAC", (long)[self soundKbps],
    [VEExportSettings sampleRateText]];
  NSString *text;
  if (_selectedPreset == VEExportPurposePicture)
    text = [NSString stringWithFormat: @"PNG, %d x %d",
                     project.width, project.height];
  else if (_selectedPreset == VEExportPurposeSound)
    text = sound;
  else
    text = [NSString stringWithFormat: @"%@, %ld x %ld, %@ fps, %@, %@",
             [_codecPopup titleOfSelectedItem],
             (long)[_widthField integerValue],
             (long)[_heightField integerValue], [_fpsField stringValue],
             BitrateText([_videoBitrateField integerValue]), sound];
  [_summaryLabel setStringValue: text];
}

- (double)frameRate
{
  return [VENumberText doubleFromString: [_fpsField stringValue]];
}

/* The GOP size counts frames; the slider keeps the seconds, because players
 * jump by them whatever the frame rate is. */
- (void)updateGOPSize
{
  NSInteger seconds = (NSInteger)[_gopSlider doubleValue];
  [_gopLabel setStringValue: [NSString stringWithFormat:
    _(@"%ld frames (%ld s)"),
    (long)([self frameRate] * seconds), (long)seconds]];
}

- (double)estimatedBytes
{
  return [VEFilmExport estimatedBytesForProject: _project
                                       settings: [self settings]];
}

/* The files were looked at: what is copied from them has its own size. */
- (void)estimateDidChange:(NSNotification *)notification
{
  if (_estimateLabel != nil && _project != nil)
    [self updateEstimate];
}

/* The encoder uses its bitrate up only when something moves, which is
 * seldom on a screen. */
- (NSString *)estimatedSizeText
{
  double megabytes = [self estimatedBytes] / 1000000.0;
  if (_selectedPreset == VEExportPurposeScreen && megabytes >= 1.0)
    return [NSString stringWithFormat: _(@"at most %.0f MB"),
                     ceil(megabytes)];
  return [VEExportSettings textForBytes: [self estimatedBytes]];
}

- (void)updateEstimate
{
  [self updateTechnicalSummary];
  [self updateGOPSize];
  double seconds = [_project.timeline totalDuration];
  NSString *length = [self formatTime: seconds];
  NSString *size = [self estimatedSizeText];
  NSString *text;
  if (_selectedPreset == VEExportPurposePicture)
    text = size;
  else if (_selectedPreset == VEExportPurposeMail
           && [[self settings] isTooLargeToMail: _project])
    text = [NSString stringWithFormat:
      _(@"This film is too long to mail: %@ long, %@"), length, size];
  else
    text = [NSString stringWithFormat: _(@"%@ long, %@"), length, size];
  VEProjectSettings *project = _project.settings;
  if (_selectedPreset != VEExportPurposePicture
      && _selectedPreset != VEExportPurposeSound
      && MIN([_widthField integerValue], [_heightField integerValue])
           < MIN(project.width, project.height))
    text = [NSString stringWithFormat: _(@"%@, scaled down from %d x %d"),
             text, project.width, project.height];
  [_estimateLabel setStringValue: text];
}

#pragma mark - Destination

- (void)browseOutputPath:(id)sender
{
  (void)sender;
  NSSavePanel *panel = [NSSavePanel savePanel];
  [panel setTitle: _(@"Export")];
  [panel setPrompt: _(@"Choose")];
  NSString *current = [_outputPathField stringValue];
  if ([current length] > 0)
    {
      [panel setDirectory: [current stringByDeletingLastPathComponent]];
      [panel setNameFieldStringValue: [current lastPathComponent]];
    }
  [panel setAllowedFileTypes: @[ [self fileExtension] ]];

  if ([panel runModal] == NSOKButton)
    {
      [_outputPathField setStringValue: [panel filename]];
      /* The dialog has asked before taking the name of a file. */
      self.confirmedPath = [panel filename];
    }
}

/* What is in the path field as a full path with an extension: a bare name
 * goes to the Movies folder. */
- (NSString *)destinationPath
{
  NSString *path = [[[_outputPathField stringValue]
    stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]
      stringByExpandingTildeInPath];
  if ([path length] == 0)
    return nil;
  if (![path isAbsolutePath])
    path = [[VEExportSettings moviesFolder] stringByAppendingPathComponent: path];
  NSString *extension = [self fileExtension];
  if (![[[path pathExtension] lowercaseString] isEqualToString: extension])
    path = [path stringByAppendingPathExtension: extension];
  return path;
}

- (NSError *)problemWithDestination:(NSString *)path
{
  return [[self settings] problemWithPath: path project: _project];
}

- (void)presentProblem:(NSError *)problem
{
  [VEErrorPanel presentMessage: [problem localizedDescription]
                   explanation: [problem localizedRecoverySuggestion]
                        detail: nil];
}

/* YES when nothing has the name yet or the user gives it up. */
- (BOOL)mayReplaceFileAtPath:(NSString *)path
{
  if (![[NSFileManager defaultManager] fileExistsAtPath: path]
      || [path isEqualToString: _confirmedPath])
    return YES;
  NSAlert *alert = [[[NSAlert alloc] init] autorelease];
  alert.messageText = [NSString stringWithFormat:
    _(@"%@ already exists. Do you want to replace it?"),
    [path lastPathComponent]];
  alert.informativeText = _(@"The file that is there now will be gone.");
  /* Return must not cost a film. */
  [alert addButtonWithTitle: _(@"Cancel")];
  [alert addButtonWithTitle: _(@"Replace")];
  return [alert runModal] == NSAlertSecondButtonReturn;
}

#pragma mark - Export

- (void)startExport:(id)sender
{
  (void)sender;
  /* Typed numbers count without leaving their field first. */
  [_exportWindow makeFirstResponder: nil];

  NSString *path = [self destinationPath];
  NSError *problem = [self problemWithDestination: path];
  if (problem != nil)
    {
      [self presentProblem: problem];
      return;
    }
  if (![self mayReplaceFileAtPath: path])
    return;
  self.confirmedPath = nil;
  [_outputPathField setStringValue: path];
  self.outputURL = [NSURL fileURLWithPath: path];
  [_exportWindow close];

  [self startFilmExport];
}

/* The playhead of the project's own window. */
- (double)playheadTime
{
  for (NSDocument *document in
         [[NSDocumentController sharedDocumentController] documents])
    if ([document isKindOfClass: [VideoDocument class]]
        && [(VideoDocument *)document project] == _project)
      return [[(VideoDocument *)document timelineController] playheadTime];
  return 0.0;
}

- (void)startFilmExport
{
  VEFilmExport *export =
    [[[VEFilmExport alloc] initWithProject: _project
                                  settings: [self settings]
                                      path: [_outputURL path]] autorelease];
  /* The user was asked. */
  export.replacesFile = YES;
  export.pictureTime = [self playheadTime];
  __block ExportPanel *panel = self;
  export.changeHandler = ^{
    [panel showProgressOfExport];
  };
  export.completionHandler = ^(NSError *warning, NSError *error) {
    if (error != nil)
      [panel exportDidFailWithError: error];
    else
      [panel exportDidFinishWithWarning: warning];
  };
  self.filmExport = export;
  self.exportStartDate = [NSDate date];
  [self showProgressPanel];
  [export start];
}

- (void)showProgressOfExport
{
  double percent = _filmExport.progress * 100.0;
  switch (_filmExport.phase)
    {
      case VEFilmExportPhaseVoices:
        [_progressBar setDoubleValue: percent];
        [_progressLabel setStringValue: [NSString stringWithFormat:
          _(@"Preparing voices... %.0f%%"), floor(percent)]];
        break;
      case VEFilmExportPhaseRendering:
        /* The timer shows the rest. */
        if (_progressTimer == nil)
          [self startProgressTimer];
        break;
      case VEFilmExportPhaseFinishing:
        [self stopProgressTimer];
        [_progressBar setDoubleValue: 100.0];
        [_progressLabel setStringValue: _(@"Finishing...")];
        [_etaField setStringValue: @""];
        [_cancelButton setEnabled: NO];
        break;
      default:
        break;
    }
}

- (void)startProgressTimer
{
  [_progressBar setDoubleValue: 0.0];
  self.exportStartDate = [NSDate date];
  self.progressTimer =
    [NSTimer scheduledTimerWithTimeInterval: 0.5
                                     target: self
                                   selector: @selector(updateProgressTimer:)
                                   userInfo: nil
                                    repeats: YES];
}

- (void)stopProgressTimer
{
  [_progressTimer invalidate];
  self.progressTimer = nil;
}

- (void)updateProgressTimer:(NSTimer *)timer
{
  (void)timer;
  NSTimeInterval elapsed = -[_exportStartDate timeIntervalSinceNow];
  double progress = _filmExport.progress;

  [_elapsedField setStringValue: [NSString stringWithFormat:
    _(@"Elapsed: %@"), [self formatTime: elapsed]]];
  /* The first seconds, spent opening the media, say little. */
  if (progress >= 0.02 && elapsed >= 2.0)
    [_etaField setStringValue:
      [self textForRemainingTime: elapsed / progress - elapsed]];
  [_progressBar setDoubleValue: progress * 100.0];
  if ([_cancelButton isEnabled])
    [_progressLabel setStringValue: [NSString stringWithFormat:
      _(@"Exporting... %.0f%%"), progress * 100.0]];
}

/* In the steps people think in. */
- (NSString *)textForRemainingTime:(NSTimeInterval)seconds
{
  if (seconds < 7.5)
    return _(@"A few seconds left");
  if (seconds < 57.5)
    return [NSString stringWithFormat: _(@"About %ld seconds left"),
                     5 * lround(seconds / 5.0)];
  if (seconds < 90.0)
    return _(@"About a minute left");
  long minutes = lround(seconds / 60.0);
  if (minutes < 60)
    return [NSString stringWithFormat: _(@"About %ld minutes left"), minutes];
  return [NSString stringWithFormat: _(@"About %ld h %ld min left"),
                   minutes / 60, minutes % 60];
}

- (NSString *)formatTime:(NSTimeInterval)seconds
{
  long total = (long)(seconds + 0.5);
  if (total >= 3600)
    return [NSString stringWithFormat: @"%ld:%02ld:%02ld",
                     total / 3600, total / 60 % 60, total % 60];
  return [NSString stringWithFormat: @"%02ld:%02ld", total / 60, total % 60];
}

- (void)exportEnded
{
  [self stopProgressTimer];
  self.filmExport = nil;
}

- (void)exportDidFinishWithWarning:(NSError *)warning
{
  [self exportEnded];
  [_progressLabel setStringValue: _(@"Export Complete!")];
  [_etaField setStringValue: @""];
  [_progressBar setDoubleValue: 100.0];
  [_cancelButton setTitle: _(@"Close")];
  [_cancelButton setKeyEquivalent: @"\r"];
  [_cancelButton setEnabled: YES];
  [_revealButton setEnabled: YES];
  [_playButton setEnabled: YES];
#if VE_UPLOAD
  [_uploadButton setEnabled: [self outputIsFilm]];
#endif
  /* In sight of whoever went on working, who keeps the keyboard. */
  [_progressWindow orderFront: nil];
  if (warning != nil)
    [VEErrorPanel presentMessage: [warning localizedDescription]
                     explanation: _(@"The film itself is complete and can be used.")
                          detail: [warning localizedRecoverySuggestion]];
#if VE_UPLOAD
  /* Asked for beside the file; the window that opens asks for the rest
   * and sends nothing before its own Upload button. */
  if ([_uploadCheckbox state] == NSOnState && [self outputIsFilm])
    [self uploadOutput: nil];
#endif
}

#if VE_UPLOAD
- (BOOL)outputIsFilm
{
  VEExportPurpose purpose = [self settings].purpose;
  return purpose != VEExportPurposeSound && purpose != VEExportPurposePicture;
}

- (void)uploadOutput:(id)sender
{
  (void)sender;
  [[VEUploadCoordinator sharedCoordinator]
    showForProject: _project
              name: _suggestedName
          playhead: [self playheadTime]
              file: [_outputURL path]];
}
#endif

- (void)exportDidFailWithError:(NSError *)error
{
  [self exportEnded];

  /* Back to the settings, to try again or to leave. */
  [_progressWindow close];
  [_exportWindow makeKeyAndOrderFront: nil];
  if ([[error domain] isEqualToString: VEMediaEngineErrorDomain]
      && [error code] == VEMediaEngineErrorCancelled)
    return;

  if ([[error domain] isEqualToString: VEExportFinisherErrorDomain]
      && [error code] == VEExportFinisherErrorDiskFull)
    {
      [VEErrorPanel presentMessage: [error localizedDescription]
                       explanation: _(@"The export was stopped and nothing was "
                         @"written. Make room or choose another disk, then "
                         @"export again.")
                            detail: nil];
      return;
    }
  /* What the renderer said can be long, so it lives behind Details. */
  NSString *reason = [error localizedDescription] ?: @"";
  /* It may end in the name of a file. */
  NSCharacterSet *ends =
    [NSCharacterSet characterSetWithCharactersInString: @".!?\u2026"];
  if ([reason length] > 0
      && ![ends characterIsMember:
             [reason characterAtIndex: [reason length] - 1]])
    reason = [reason stringByAppendingString: @"."];
  [VEErrorPanel presentMessage: _(@"The film could not be exported.")
                   explanation: [NSString stringWithFormat: @"%@ %@",
                                  reason, _(@"Nothing was written.")]
                        detail: [error localizedRecoverySuggestion]];
}

- (void)cancelProgress:(id)sender
{
  (void)sender;
  if (![self isExporting])
    {
      [_progressWindow close];
      return;
    }
  /* Nothing is lost: what has been prepared stays. */
  if (_filmExport.phase == VEFilmExportPhaseVoices)
    {
      [self cancelExport];
      return;
    }
  if (-[_exportStartDate timeIntervalSinceNow] > kLongExportSeconds)
    {
      NSAlert *alert = [[[NSAlert alloc] init] autorelease];
      alert.messageText = _(@"Stop the export?");
      alert.informativeText =
        _(@"What has been exported so far will be thrown away.");
      [alert addButtonWithTitle: _(@"Continue Exporting")];
      [alert addButtonWithTitle: _(@"Stop Export")];
      if ([alert runModal] == NSAlertFirstButtonReturn)
        return;
    }
  /* It may have come to its end while the question was up. */
  if (_filmExport.phase != VEFilmExportPhaseRendering)
    return;
  [_cancelButton setEnabled: NO];
  [_progressLabel setStringValue: _(@"Stopping...")];
  [_filmExport cancel];
}

- (void)revealOutput:(id)sender
{
  (void)sender;
  /* Without the folder the file manager shows the top of the disk. */
  NSString *path = [_outputURL path];
  [[NSWorkspace sharedWorkspace] selectFile: path
    inFileViewerRootedAtPath: [path stringByDeletingLastPathComponent]];
}

- (void)playOutput:(id)sender
{
  (void)sender;
  if (![[NSWorkspace sharedWorkspace] openFile: [_outputURL path]])
    [VEErrorPanel presentMessage: [NSString stringWithFormat:
        _(@"%@ could not be opened."), [[_outputURL path] lastPathComponent]]
                     explanation: _(@"No application for this kind of file was "
                       @"found. The file is complete; Show in Folder shows "
                       @"where it is.")
                          detail: nil];
}

#pragma mark - Window Building

/* A label that wraps, for a sentence or two in small type. */
- (NSTextField *)noteWithWidth:(CGFloat)width lines:(NSInteger)lines
{
  NSTextField *note = [VEDialogLayout valueLabelWithString: @"" width: width];
  [note setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  [[note cell] setWraps: YES];
  [note setFrameSize: NSMakeSize(width, lines * 15.0 + 2.0)];
  return note;
}

- (void)buildExportWindow
{
  /* Wide enough for the four GPU choices on one line, which keeps the
   * tallest pane, and so the window, within the dialog height limit. */
  const CGFloat contentWidth = 600;
  const CGFloat paneInset = METRICS_SPACE_16;
  const CGFloat popupWidth = 200;
  const CGFloat purposeWidth = 240;
  const CGFloat numberWidth = 80;
  const CGFloat sliderWidth = 200;
  const CGFloat valueWidth = 150;

  _exportWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, contentWidth, 300)
                                             styleMask: (NSTitledWindowMask
                                                        | NSClosableWindowMask
                                                        | NSMiniaturizableWindowMask)
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
  [_exportWindow setTitle: _(@"Export Movie")];
  [_exportWindow setDelegate: self];
  [_exportWindow setReleasedWhenClosed: NO];

  NSView *content = _exportWindow.contentView;
  _settingsTabs = [[NSTabView alloc] initWithFrame:
    NSMakeRect(0, 0, contentWidth - METRICS_CONTENT_SIDE_MARGIN * 2, 300)];
  NSRect paneFrame = [_settingsTabs contentRect];

  /* One label column for all panes so that switching tabs does not shift
   * the controls sideways. */
  CGFloat labelWidth = [VEDialogLayout widthOfLabels: @[
    _(@"Make It For:"), _(@"Save As:"), _(@"Container:"), _(@"Resolution:"), _(@"Frame Rate:"),
    _(@"Text:"), _(@"Position:"), _(@"Opacity:"), _(@"Codec:"), _(@"Video Bitrate:"),
    _(@"Audio Bitrate:"), _(@"Sample Rate:"), _(@"GOP Size:"), _(@"GPU Acceleration:")]];

  VEDialogLayout *layout = [[VEDialogLayout alloc] initWithView: content
                                                            left: METRICS_CONTENT_SIDE_MARGIN
                                                      labelWidth: labelWidth];
  CGFloat mainWidth = contentWidth - METRICS_CONTENT_SIDE_MARGIN - [layout controlX];

  _presetPopup = [[VEDialogLayout popUpButtonWithItems: @[]
                                                 width: purposeWidth] retain];
  for (NSNumber *purpose in [VEExportSettings purposes])
    {
      if ([purpose integerValue] == VEExportPurpose720)
        [[_presetPopup menu] addItem: [NSMenuItem separatorItem]];
      [_presetPopup addItemWithTitle:
        _([VEExportSettings titleOfPurpose: [purpose integerValue]])];
      [[_presetPopup lastItem] setTag: [purpose integerValue]];
    }
  [_presetPopup setTarget: self];
  [_presetPopup setAction: @selector(presetChanged:)];
  [_presetPopup setToolTip:
    _(@"What the film is for. Container, codec, resolution and bitrate "
      @"follow from it and are shown below.")];
  [layout addRowWithLabel: _(@"Make It For:") controls: @[_presetPopup]];

  _explanationLabel = [[self noteWithWidth: mainWidth lines: 2] retain];
  [layout addRowWithLabel: nil controls: @[_explanationLabel]];

  NSButton *browseButton = [VEDialogLayout pushButtonWithTitle: _(@"Choose...")
                                                        target: self
                                                        action: @selector(browseOutputPath:)];
  [browseButton setToolTip: _(@"Choose the folder and the name of the film")];
  _outputPathField = [[VEDialogLayout textFieldWithWidth:
    mainWidth - METRICS_SPACE_12 - NSWidth([browseButton frame])] retain];
  [_outputPathField setToolTip: _(@"Name and place of the exported film")];
  [layout addRowWithLabel: _(@"Save As:") controls: @[_outputPathField, browseButton]];
#if VE_UPLOAD
  _uploadCheckbox =
    [[VEDialogLayout checkboxWithTitle: UL(@"Then Upload to YouTube...")
                                target: nil
                                action: NULL] retain];
  [_uploadCheckbox setToolTip:
    UL(@"After the export, opens the window in which the film gets its "
       @"title and is sent to your YouTube channel. Nothing is uploaded "
       @"before you click Upload there.")];
  [layout addToggleRowWithLabel: @"" controls: @[_uploadCheckbox]];
#endif

  _summaryLabel = [[self noteWithWidth: mainWidth lines: 1] retain];
  [_summaryLabel setToolTip:
    _(@"What the exported file will be: video codec, resolution, frame rate "
      @"and video bitrate, then audio codec, audio bitrate and sample rate. "
      @"More Settings changes them.")];
  [layout addRowWithLabel: nil controls: @[_summaryLabel]];

  _estimateLabel = [[self noteWithWidth: mainWidth lines: 1] retain];
  [[NSNotificationCenter defaultCenter]
    addObserver: self selector: @selector(estimateDidChange:)
           name: VEFilmExportEstimateDidChangeNotification object: nil];
  [_estimateLabel setToolTip:
    _(@"How long and at most how large the exported film will be. Scaling "
      @"down saves space, but small text, as in a recording of the screen, "
      @"gets harder to read; Screen Recording and Best Quality keep the "
      @"size of the project")];
  [layout addRowWithLabel: nil controls: @[_estimateLabel]];

  NSView *generalPane = [[[NSView alloc] initWithFrame: paneFrame] autorelease];
  VEDialogLayout *general = [[[VEDialogLayout alloc] initWithView: generalPane
                                                              left: paneInset
                                                        labelWidth: labelWidth] autorelease];
  /* The tab pane is lighter than the window. */
  general.labelsFillBackground = NO;
  CGFloat fieldWidth = NSWidth(paneFrame) - paneInset - [general controlX];

  _formatPopup = [[VEDialogLayout popUpButtonWithItems: @[_(@"MP4"), @"WebM", _(@"MOV"), _(@"Matroska MKV")]
                                                 width: popupWidth] retain];
  [_formatPopup selectItemAtIndex: 0];
  [_formatPopup setTarget: self];
  [_formatPopup setAction: @selector(formatChanged:)];
  [_formatPopup setToolTip:
    _(@"The file format that holds picture and sound together. MP4 plays "
      @"almost everywhere, WebM is for web pages, MOV for other editing "
      @"programs and MKV for keeping.")];
  [general addRowWithLabel: _(@"Container:") controls: @[_formatPopup]];

  _widthField = [[VEDialogLayout textFieldWithWidth: numberWidth] retain];
  [_widthField setToolTip:
    _(@"Width of the picture in pixels. A higher resolution shows more detail "
      @"and needs a higher bitrate.")];
  _heightField = [[VEDialogLayout textFieldWithWidth: numberWidth] retain];
  [_heightField setToolTip:
    _(@"Height of the picture in pixels. 1080 is Full HD, 2160 is 4K.")];
  [general addRowWithLabel: _(@"Resolution:")
                  controls: @[_widthField, [VEDialogLayout transparentLabelWithString: @"x"], _heightField]];

  _fpsField = [[VEDialogLayout textFieldWithWidth: numberWidth] retain];
  [_fpsField setToolTip:
    _(@"Frames per second (fps). Best left as in the project: another frame "
      @"rate has to drop or repeat frames, which makes movement jerk.")];
  [general addRowWithLabel: _(@"Frame Rate:")
                  controls: @[_fpsField, [VEDialogLayout transparentLabelWithString: @"fps"]]];

  [general beginGroup];
  _chaptersCheckbox = [[VEDialogLayout checkboxWithTitle: _(@"Include Chapter Markers")
                                                  target: nil
                                                  action: NULL] retain];
  [_chaptersCheckbox setToolTip:
    _(@"Writes the markers of the timeline into the file as chapters, which "
      @"players show as a list to jump to")];
  [general addToggleRowWithLabel: nil controls: @[_chaptersCheckbox]];

  NSView *watermarkPane = [[[NSView alloc] initWithFrame: paneFrame] autorelease];
  VEDialogLayout *watermark = [[[VEDialogLayout alloc] initWithView: watermarkPane
                                                                left: paneInset
                                                          labelWidth: labelWidth] autorelease];
  /* The tab pane is lighter than the window. */
  watermark.labelsFillBackground = NO;

  _watermarkCheckbox = [[VEDialogLayout checkboxWithTitle: _(@"Add Watermark")
                                                   target: self
                                                   action: @selector(watermarkToggled:)] retain];
  [_watermarkCheckbox setToolTip:
    _(@"Show a text or a logo over the whole film")];
  [watermark addToggleRowWithLabel: nil controls: @[_watermarkCheckbox]];

  [watermark beginGroup];
  _watermarkBrowseButton = [[VEDialogLayout pushButtonWithTitle: _(@"Picture...")
                                                         target: self
                                                         action: @selector(watermarkBrowseImage:)] retain];
  [_watermarkBrowseButton setEnabled: NO];
  [_watermarkBrowseButton setToolTip: _(@"Use a picture, such as a logo, instead of text")];
  _watermarkTextField = [[VEDialogLayout textFieldWithWidth:
    fieldWidth - METRICS_SPACE_12 - NSWidth([_watermarkBrowseButton frame])] retain];
  [_watermarkTextField setPlaceholderString: _(@"Enter watermark text")];
  [_watermarkTextField setEnabled: NO];
  [_watermarkTextField setToolTip: _(@"The text to show, or the path of a picture")];
  [watermark addRowWithLabel: _(@"Text:")
                    controls: @[_watermarkTextField, _watermarkBrowseButton]];

  _watermarkPositionPopup = [[VEDialogLayout popUpButtonWithItems: @[_(@"Top Left"), _(@"Top Right"), _(@"Bottom Left"), _(@"Bottom Right"), _(@"Center")]
                                                            width: popupWidth] retain];
  [_watermarkPositionPopup selectItemAtIndex: 3];
  [_watermarkPositionPopup setEnabled: NO];
  [_watermarkPositionPopup setToolTip: _(@"Where in the picture it is shown")];
  [watermark addRowWithLabel: _(@"Position:") controls: @[_watermarkPositionPopup]];

  _watermarkOpacitySlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                                    minValue: 0.1
                                                    maxValue: 1.0] retain];
  [_watermarkOpacitySlider setDoubleValue: 0.7];
  [_watermarkOpacitySlider setEnabled: NO];
  [_watermarkOpacitySlider setToolTip: _(@"How strongly it covers the picture")];
  [watermark addRowWithLabel: _(@"Opacity:") controls: @[_watermarkOpacitySlider]];

  NSView *advancedPane = [[[NSView alloc] initWithFrame: paneFrame] autorelease];
  VEDialogLayout *advanced = [[[VEDialogLayout alloc] initWithView: advancedPane
                                                               left: paneInset
                                                         labelWidth: labelWidth] autorelease];
  /* The tab pane is lighter than the window. */
  advanced.labelsFillBackground = NO;

  _codecPopup = [[VEDialogLayout popUpButtonWithItems: @[@"H.264", _(@"H.265/HEVC"), _(@"VP9"), _(@"AV1")]
                                                width: popupWidth] retain];
  [_codecPopup selectItemAtIndex: 0];
  [_codecPopup setTarget: self];
  [_codecPopup setAction: @selector(codecChanged:)];
  [_codecPopup setToolTip:
    _(@"The method that compresses the picture. H.264 plays everywhere; H.265, "
      @"VP9 and AV1 make smaller files, take longer and need newer players.")];
  [advanced addRowWithLabel: _(@"Codec:") controls: @[_codecPopup]];

  _videoBitrateField = [[VEDialogLayout textFieldWithWidth: numberWidth] retain];
  [_videoBitrateField setToolTip:
    _(@"How much data each second of video gets. More looks better and makes a "
      @"larger file; 8000 kbit/s (8 Mbit/s) is usual for Full HD on the web.")];
  [advanced addRowWithLabel: _(@"Video Bitrate:")
                   controls: @[_videoBitrateField,
                               [VEDialogLayout transparentLabelWithString: @"kbit/s"]]];
  for (NSTextField *field in @[ _widthField, _heightField, _fpsField,
                                _videoBitrateField ])
    [[NSNotificationCenter defaultCenter]
      addObserver: self
         selector: @selector(sizeFieldDidChange:)
             name: NSControlTextDidChangeNotification
           object: field];

  _audioBitratePopup = [[VEDialogLayout popUpButtonWithItems: @[@"128 kbit/s", @"192 kbit/s", @"256 kbit/s", @"320 kbit/s"]
                                                       width: popupWidth] retain];
  [_audioBitratePopup selectItemAtIndex: 1];
  [_audioBitratePopup setTarget: self];
  [_audioBitratePopup setAction: @selector(audioBitrateChanged:)];
  [_audioBitratePopup setToolTip:
    _(@"How much data each second of sound gets. 192 kbit/s is good for most "
      @"films, 320 kbit/s for music.")];
  [advanced addRowWithLabel: _(@"Audio Bitrate:") controls: @[_audioBitratePopup]];

  NSTextField *sampleRate =
    [VEDialogLayout transparentLabelWithString:
      [VEExportSettings sampleRateText]];
  [sampleRate setToolTip:
    _(@"How many times a second the sound is measured. Video uses 48 kHz, so "
      @"every export does; sound recorded at 44.1 kHz is converted.")];
  [advanced addRowWithLabel: _(@"Sample Rate:") controls: @[sampleRate]];

  _gopSlider = [[VEDialogLayout sliderWithWidth: sliderWidth
                                       minValue: 1
                                       maxValue: 30] retain];
  [_gopSlider setDoubleValue: 2];
  [_gopSlider setTarget: self];
  [_gopSlider setAction: @selector(gopSizeChanged:)];
  [_gopSlider setToolTip:
    _(@"GOP means group of pictures: the frames from one keyframe, which is "
      @"stored whole, to the next. A long GOP makes a smaller file, a short one "
      @"lets players jump more exactly. 2 seconds suit most video sites.")];
  _gopLabel = [[VEDialogLayout valueLabelWithString: @"" width: valueWidth] retain];
  [_gopLabel setDrawsBackground: NO];
  [advanced addRowWithLabel: _(@"GOP Size:") controls: @[_gopSlider, _gopLabel]];

  [advanced beginGroup];
  /* Known before sizing the radio, since its title decides its width. */
  NSString *autoTitle = ([VEExportTask vaapiAvailable] || [VEExportTask nvencAvailable])
                        ? _(@"Auto") : _(@"Auto (none)");
  _gpuRadioNone = [[VEDialogLayout radioButtonWithTitle: _(@"None")
                                                 target: self
                                                 action: @selector(gpuRadioChanged:)] retain];
  [_gpuRadioNone setToolTip:
    _(@"Software encoding on the CPU: slower, but the best picture for the "
      @"bitrate")];
  _gpuRadioAuto = [[VEDialogLayout radioButtonWithTitle: autoTitle
                                                 target: self
                                                 action: @selector(gpuRadioChanged:)] retain];
  [_gpuRadioAuto setState: NSOnState];
  [_gpuRadioAuto setToolTip: [self detectGpuForTooltip] ?: _(@"No GPU detected")];
  _gpuRadioVAAPI = [[VEDialogLayout radioButtonWithTitle: @"VAAPI"
                                                  target: self
                                                  action: @selector(gpuRadioChanged:)] retain];
  [_gpuRadioVAAPI setToolTip: 
    _(@"Hardware encoding through VAAPI, which many graphics chips offer. Much "
      @"faster, at slightly less quality for the same bitrate.")];
  _gpuRadioNVENC = [[VEDialogLayout radioButtonWithTitle: @"NVENC"
                                                  target: self
                                                  action: @selector(gpuRadioChanged:)] retain];
  [_gpuRadioNVENC setToolTip: 
    _(@"Hardware encoding through NVENC, the video encoder on some graphics "
      @"cards. Much faster, at slightly less quality for the same bitrate.")];
  [advanced addToggleRowWithLabel: _(@"GPU Acceleration:")
                         controls: @[_gpuRadioNone, _gpuRadioAuto, _gpuRadioVAAPI, _gpuRadioNVENC]];
  [self updateGpuRadioStates];

  NSArray *panes = @[
    @[@"General", _(@"General"), generalPane, general],
    @[@"Watermark", _(@"Watermark"), watermarkPane, watermark],
    @[@"Advanced", _(@"Advanced"), advancedPane, advanced]
  ];
  CGFloat paneHeight = 0;
  for (NSArray *pane in panes)
    {
      VEDialogLayout *form = pane[3];
      paneHeight = MAX(paneHeight, [form height] + paneInset * 2);
    }

  /* The tab strip and border take whatever the theme draws around a pane,
   * so size the tab view from the pane rather than the other way round. */
  CGFloat chromeHeight = NSHeight([_settingsTabs frame]) - NSHeight(paneFrame);
  [_settingsTabs setFrameSize:
    NSMakeSize(NSWidth([_settingsTabs frame]), paneHeight + chromeHeight)];
  paneFrame = [_settingsTabs contentRect];
  for (NSArray *pane in panes)
    {
      NSView *view = pane[2];
      VEDialogLayout *form = pane[3];
      [view setFrame: paneFrame];
      [form moveToTop: NSHeight(paneFrame) - paneInset];

      NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier: pane[0]];
      [item setLabel: pane[1]];
      [item setView: view];
      [_settingsTabs addTabViewItem: item];
      [item release];
    }
  [layout addFullWidthView: _settingsTabs];
  /* Windows have whole sizes: with a fraction, which a scaled screen gives,
   * the window became smaller each time the settings were closed. */
  _settingsHeight = ceil(NSHeight([_settingsTabs frame]) + METRICS_SPACE_16);

  NSButton *cancelButton = [VEDialogLayout pushButtonWithTitle: _(@"Cancel")
                                                        target: self
                                                        action: @selector(cancelExportAction:)];
  [cancelButton setKeyEquivalent: @"\e"];
  [cancelButton setToolTip: _(@"Close without exporting")];
  NSButton *exportButton = [VEDialogLayout pushButtonWithTitle: _(@"Export")
                                                        target: self
                                                        action: @selector(startExport:)];
  [exportButton setKeyEquivalent: @"\r"];
  [exportButton setToolTip: _(@"Start writing the film")];

  /* Everything keeps its distance to the top while the settings open and
   * close; the buttons keep theirs to the bottom. */
  [layout finishInWindow: _exportWindow buttons: @[exportButton, cancelButton]];
  [layout release];
  for (NSView *view in [content subviews])
    if (view != exportButton && view != cancelButton)
      [view setAutoresizingMask: NSViewMinYMargin];

  /* As wide as the longer of its two titles. */
  _settingsButton = [[VEDialogLayout pushButtonWithTitle: _(@"Fewer Settings")
                                                  target: self
                                                  action: @selector(toggleSettings:)] retain];
  CGFloat buttonWidth = NSWidth([_settingsButton frame]);
  NSButton *closed = [VEDialogLayout pushButtonWithTitle: _(@"More Settings")
                                                  target: nil action: NULL];
  [_settingsButton setFrameSize:
    NSMakeSize(MAX(buttonWidth, NSWidth([closed frame])), METRICS_BUTTON_HEIGHT)];
  [_settingsButton setToolTip:
    _(@"Show or hide container, resolution, codec, bitrate and watermark")];
  [VEDialogLayout placeAlternateButton: _settingsButton inView: content];
  [self showSettings: NO];
}

- (void)toggleSettings:(id)sender
{
  (void)sender;
  [self showSettings: [_settingsTabs isHidden]];
}

- (void)showSettings:(BOOL)show
{
  [_settingsButton setTitle: show ? _(@"Fewer Settings") : _(@"More Settings")];
  if (show == ![_settingsTabs isHidden])
    return;
  NSRect frame = [_exportWindow frame];
  CGFloat change = show ? _settingsHeight : -_settingsHeight;
  frame.origin.y -= change;
  frame.size.height += change;
  CGFloat bottom = NSMinY([[NSScreen mainScreen] visibleFrame]);
  if (NSMinY(frame) < bottom)
    frame.origin.y = bottom;
  [_settingsTabs setHidden: !show];
  [_exportWindow setFrame: frame display: YES];
}

- (void)cancelExportAction:(id)sender
{
  (void)sender;
  [_exportWindow close];
}

- (void)buildProgressButtons
{
  _cancelButton = [[VEDialogLayout pushButtonWithTitle: _(@"Cancel")
                                                target: self
                                                action: @selector(cancelProgress:)] retain];
  [_cancelButton setToolTip: _(@"Stop the export, or close this window when it is done")];
  _playButton = [[VEDialogLayout pushButtonWithTitle: _(@"Play It")
                                              target: self
                                              action: @selector(playOutput:)] retain];
  [_playButton setToolTip: _(@"Open the exported file")];
  _revealButton = [[VEDialogLayout pushButtonWithTitle: _(@"Show in Folder")
                                                target: self
                                                action: @selector(revealOutput:)] retain];
  [_revealButton setToolTip: _(@"Show where the exported file is")];

#if VE_UPLOAD
  _uploadButton = [[VEDialogLayout pushButtonWithTitle: UL(@"Upload to YouTube...")
                                                target: self
                                                action: @selector(uploadOutput:)] retain];
  [_uploadButton setToolTip:
    UL(@"Send the exported film to your YouTube channel. A window asks "
       @"for title and visibility first.")];
#endif
}

- (void)buildProgressWindow
{
  [self buildProgressButtons];
  /* All buttons stand side by side, in every language. */
  CGFloat width = NSWidth([_cancelButton frame]) + NSWidth([_playButton frame])
    + NSWidth([_revealButton frame]) + METRICS_SPACE_20
    + METRICS_BUTTON_HORIZ_INTERSPACE;
#if VE_UPLOAD
  width += NSWidth([_uploadButton frame]) + METRICS_BUTTON_HORIZ_INTERSPACE;
#endif
  const CGFloat innerWidth =
    MAX(width, METRICS_ALERT_MIN_WIDTH - METRICS_CONTENT_SIDE_MARGIN * 2);
  const CGFloat contentWidth = innerWidth + METRICS_CONTENT_SIDE_MARGIN * 2;
  const CGFloat halfWidth = floor((innerWidth - METRICS_SPACE_8) / 2);

  _progressWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, contentWidth, 100)
                                              styleMask: (NSTitledWindowMask
                                                         | NSClosableWindowMask)
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
  [_progressWindow setTitle: _(@"Export")];
  [_progressWindow setDelegate: self];
  [_progressWindow setReleasedWhenClosed: NO];

  NSView *content = _progressWindow.contentView;
  VEDialogLayout *layout = [[VEDialogLayout alloc] initWithView: content
                                                            left: METRICS_CONTENT_SIDE_MARGIN
                                                      labelWidth: 0];

  _progressLabel = [[VEDialogLayout valueLabelWithString: _(@"Exporting...")
                                                   width: innerWidth] retain];
  [layout addCaption: _progressLabel];

  /* Where the film is being written, so a long export can be left alone
   * and still be found afterwards (SPEC 29). */
  _destinationLabel = [[VEDialogLayout valueLabelWithString: @""
                                                      width: innerWidth] retain];
  [_destinationLabel setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  [[_destinationLabel cell] setLineBreakMode: NSLineBreakByTruncatingMiddle];
  [layout addCaption: _destinationLabel];

  _progressBar = [[VEDialogLayout progressBarWithWidth: innerWidth] retain];
  [_progressBar setMinValue: 0.0];
  [_progressBar setMaxValue: 100.0];
  [_progressBar setIndeterminate: NO];
  [_progressBar setDoubleValue: 0.0];
  [layout addFullWidthView: _progressBar];

  _elapsedField = [[VEDialogLayout valueLabelWithString: _(@"Elapsed: 00:00")
                                                  width: halfWidth] retain];
  _etaField = [[VEDialogLayout valueLabelWithString: @""
                                              width: halfWidth] retain];
  [_etaField setAlignment: NSRightTextAlignment];
  [layout addRowWithLabel: nil controls: @[_elapsedField, _etaField]];

#if VE_UPLOAD
  [layout finishInWindow: _progressWindow
                 buttons: @[_cancelButton, _playButton, _uploadButton]];
#else
  [layout finishInWindow: _progressWindow buttons: @[_cancelButton, _playButton]];
#endif
  [VEDialogLayout placeAlternateButton: _revealButton inView: content];
  [layout release];
}

#pragma mark - NSWindowDelegate

/* Closing the progress window means what its button means at that time. */
- (BOOL)windowShouldClose:(id)window
{
  if (window != _progressWindow || ![self isExporting])
    return YES;
  if ([_cancelButton isEnabled])
    [self cancelProgress: window];
  return NO;
}

#pragma mark - GPU Detection

- (NSString *)detectGpuForTooltip
{
  if ([VEExportTask pathOfExecutable: @"nvidia-smi"] != nil)
    return _(@"NVIDIA GPU detected - NVENC available");

  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *renderDevs = [fm contentsOfDirectoryAtPath: @"/dev/dri" error: nil];
  for (NSString *entry in renderDevs)
    {
      if ([entry hasPrefix: @"renderD"])
        return _(@"Intel GPU detected - VAAPI available");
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

- (void)watermarkToggled:(id)sender
{
  NSButton *checkbox = sender;
  BOOL enabled = (checkbox.state == NSOnState);
  [_watermarkTextField setEnabled: enabled];
  [_watermarkBrowseButton setEnabled: enabled];
  [_watermarkPositionPopup setEnabled: enabled];
  [_watermarkOpacitySlider setEnabled: enabled];
}

- (void)watermarkBrowseImage:(id)sender
{
  (void)sender;
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle: _(@"Select Watermark Image")];
  if ([panel runModalForTypes: @[ @"png", @"jpg", @"jpeg", @"tif", @"tiff",
                                  @"svg", @"bmp", @"gif", @"webp" ]]
      == NSOKButton)
    [_watermarkTextField setStringValue: [panel filename]];
}

- (void)gopSizeChanged:(id)sender
{
  (void)sender;
  [self updateGOPSize];
}

@end
