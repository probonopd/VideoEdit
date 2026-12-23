/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ExportPanel.h"

#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"
#import "VEBackgroundTask.h"
#import "VEExportFinisher.h"

#import "VEExportTask.h"
#import "VEVoiceCache.h"
#import "VEVoiceWait.h"
#import "VEErrorPanel.h"
#import "VEMLTEngine.h"
#import "VEInputEvents.h"
#import "VEClip.h"
#import "VETrack.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEMediaEngine.h"
#import "VEProjectSettings.h"
#import "TimelineController.h"
#import "VideoDocument.h"


static NSString * const kFormatMP4 = @"mp4";
static NSString * const kFormatWebM = @"webm";
static NSString * const kFormatMOV = @"mov";
static NSString * const kFormatMKV = @"mkv";
static NSString * const kFormatSound = @"m4a";
static NSString * const kFormatPicture = @"png";

/* What the film is for; also the tags of the popup's items. */
typedef NS_ENUM(NSInteger, VEExportPurpose)
{
  VEExportPurposeBest = 0,
  VEExportPurposeWeb,
  VEExportPurposeScreen,
  VEExportPurposeUpright,
  VEExportPurposeMail,
  VEExportPurposeSound,
  VEExportPurposePicture,
  VEExportPurpose720,
  VEExportPurpose1080,
  VEExportPurpose2160,
  /* The technical settings as the user set them. */
  VEExportPurposeCustom
};

/* The frame rate always stays the project's, since changing it repeats or
 * drops frames. */
typedef struct
{
  VEExportPurpose purpose;
  NSString *title;
  NSString *explanation;
  int shortSide;          // 0: the project's own size
  BOOL enlarges;          // NO: a smaller project keeps its size
  double bitsPerPixel;    // of H.264 video
  NSInteger audioIndex;
} VEExportPurposeSpec;

static const VEExportPurposeSpec kPurposes[] = {
  { VEExportPurposeBest, @"Best Quality",
    @"The film as large as the project, with hardly any loss. For keeping, "
    @"for a television or for working on it further.", 0, NO, 0.20, 3 },
  { VEExportPurposeWeb, @"Web",
    @"Plays in every browser and is accepted by every video site.",
    1080, NO, 0.12, 1 },
  { VEExportPurposeScreen, @"Screen Recording",
    @"Keeps every pixel of the project, so that text stays sharp, in a "
    @"small file.", 0, NO, 0.10, 1 },
  { VEExportPurposeUpright, @"Vertical Video 9:16",
    @"Fills the screen of a phone held upright. A film that is wider than "
    @"high gets black bars above and below.", 1080, YES, 0.12, 1 },
  { VEExportPurposeMail, @"Small Enough to Mail",
    @"Stays under the 25 MB most mail services accept. The longer the film, "
    @"the smaller the picture.", 720, NO, 0.10, 0 },
  { VEExportPurposeSound, @"Audio Only",
    @"Only what is heard, as an M4A file for a phone or a music player.",
    0, NO, 0, 2 },
  { VEExportPurposePicture, @"Still Image",
    @"The frame at the playhead, as a PNG file.", 0, NO, 0, 0 },
  { VEExportPurpose720, @"HD 720p",
    @"For older televisions and players.", 720, YES, 0.15, 1 },
  { VEExportPurpose1080, @"Full HD 1080p",
    @"For televisions, projectors and discs.", 1080, YES, 0.15, 1 },
  { VEExportPurpose2160, @"4K 2160p",
    @"For large screens. Only sharper when the shots are 4K as well.",
    2160, YES, 0.12, 1 },
  { VEExportPurposeCustom, @"Custom",
    @"Container, codec, resolution and bitrate as set below.", 0, NO, 0, 1 },
};
static const NSInteger kPurposeCount = sizeof(kPurposes) / sizeof(kPurposes[0]);

/* Mail grows by more than a third on its way, so 18 MB arrive as 25. */
static const double kMailKilobits = 18.0 * 8000.0;
/* The rate every export is mixed at. */
static NSString * const kSampleRate = @"48 kHz";
static const NSInteger kSoundKbps[] = { 128, 192, 256, 320 };
static const NSInteger kMinimumVideoKbps = 150;
static const NSInteger kMaximumVideoKbps = 100000;
/* A cancel of an export that ran longer than this is asked about. */
static const NSTimeInterval kLongExportSeconds = 30.0;

/* Encoders want even sizes. */
static int EvenSize(double size)
{
  return 2 * (int)lround(size / 2.0);
}

static NSInteger VideoKbps(double bitsPerPixel, int width, int height, double fps)
{
  double kbps = bitsPerPixel * width * height * fps / 1000.0;
  /* Small pictures need more for each of their pixels. */
  kbps = MAX(kbps, 1000.0);
  return (NSInteger)(100 * lround(kbps / 100.0));
}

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
/* While the film waits for its enhanced voices. */
@property (nonatomic, retain) VEVoiceWait *voiceWait;
@property (nonatomic, assign) NSInteger selectedPreset;
@property (nonatomic, retain) NSURL *outputURL;
/* Where the film is while it is rendered, see VEExportFinisher. */
@property (nonatomic, copy) NSString *workingPath;
/* A name the save dialog has already asked about. */
@property (nonatomic, copy) NSString *confirmedPath;
@property (nonatomic, retain) NSDictionary *exportSettings;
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
  [_workingPath release];
  [_confirmedPath release];
  [_exportSettings release];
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
  [_exportTask release];
  [_voiceWait cancel];
  [_voiceWait release];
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
  [super dealloc];
}

#pragma mark - Public API

/* The container format chosen in the settings. */
- (NSString *)selectedFormat
{
  switch ([_formatPopup indexOfSelectedItem])
    {
      case 1: return kFormatWebM;
      case 2: return kFormatMOV;
      case 3: return kFormatMKV;
      default: return kFormatMP4;
    }
}

- (NSString *)fileExtension
{
  if (_selectedPreset == VEExportPurposeSound)
    return kFormatSound;
  if (_selectedPreset == VEExportPurposePicture)
    return kFormatPicture;
  return [self selectedFormat];
}

/* The encoder library's name of the container. */
- (NSString *)containerName
{
  NSString *extension = [self fileExtension];
  if ([extension isEqualToString: kFormatMKV])
    return @"matroska";
  if ([extension isEqualToString: kFormatSound])
    return @"ipod";
  return extension;
}

/* A path the user chose keeps its folder and name; only an extension
 * that names one of the formats is replaced. */
- (void)updatePathExtension
{
  NSString *path = [_outputPathField stringValue];
  NSArray *formats = @[ kFormatMP4, kFormatWebM, kFormatMOV, kFormatMKV,
                        kFormatSound, kFormatPicture ];
  if ([path length] == 0
      || ![formats containsObject: [[path pathExtension] lowercaseString]])
    return;
  [_outputPathField setStringValue:
    [[path stringByDeletingPathExtension]
      stringByAppendingPathExtension: [self fileExtension]]];
}

- (NSString *)moviesFolder
{
  NSArray *movies = NSSearchPathForDirectoriesInDomains(
    NSMoviesDirectory, NSUserDomainMask, YES);
  if ([movies count] == 0)
    [NSException raise: NSInternalInconsistencyException
                format: @"There is no Movies folder to export to"];
  return [movies firstObject];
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
  double recorded = 0.0, all = 0.0;
  for (VEClip *clip in _project.timeline.mainTrack.clips)
    {
      NSString *path = clip.assetID == nil ? nil
        : [[_project assetWithID: clip.assetID].fileURL path];
      all += clip.timelineDuration;
      if (path != nil && [[NSFileManager defaultManager] isReadableFileAtPath:
                           [VEInputEvents pathForRecording: path]])
        recorded += clip.timelineDuration;
    }
  if (recorded > all / 2.0)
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
      [[[self moviesFolder] stringByAppendingPathComponent: _suggestedName]
        stringByAppendingPathExtension: [self fileExtension]]];

  /* Markers with names are chapters; what the user decides for a project
   * stays until another one is exported. */
  BOOL hasMarkers = NO, hasNames = NO;
  for (VETimelineMarker *marker in _project.timeline.markers)
    {
      hasMarkers = YES;
      if ([marker.label length] > 0)
        hasNames = YES;
    }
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

  [_progressWindow center];
  [_progressWindow makeKeyAndOrderFront: nil];
}

/* From the click on Export until the film has its name. */
- (BOOL)isExporting
{
  return _workingPath != nil;
}

- (void)cancelExport
{
  if (_voiceWait != nil)
    {
      [_voiceWait cancel];
      [self voicesDidEndWithError:
        [NSError errorWithDomain: VEMediaEngineErrorDomain
                            code: VEMediaEngineErrorCancelled userInfo: nil]];
      return;
    }
  if (_exportTask != nil && [_exportTask isRunning])
    [_exportTask cancel];
}

#pragma mark - Purposes

- (const VEExportPurposeSpec *)selectedSpec
{
  return &kPurposes[_selectedPreset];
}

/* Size and bitrate for a film that has to stay below a number of
 * kilobits: the picture gets smaller before it falls apart. */
- (void)fitSize:(int *)width height:(int *)height kbps:(NSInteger *)kbps
       intoKilobits:(double)kilobits
{
  double seconds = MAX([_project.timeline totalDuration], 1.0);
  double available = kilobits / seconds - kSoundKbps[0];
  double fps = _project.settings.fps;
  double shape = MAX(*width, *height) / (double)MIN(*width, *height);
  int shortSide = MIN(*width, *height);
  static const int sizes[] = { 720, 540, 480, 360, 240 };
  for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++)
    {
      double needed = 0.05 * sizes[i] * sizes[i] * shape * fps / 1000.0;
      shortSide = MIN(shortSide, sizes[i]);
      if (needed <= available)
        break;
    }
  double scale = shortSide / (double)MIN(*width, *height);
  *width = EvenSize(*width * scale);
  *height = EvenSize(*height * scale);
  *kbps = MAX(kMinimumVideoKbps, MIN(*kbps, (NSInteger)available));
}

- (void)applyPurpose:(NSInteger)purpose
{
  _selectedPreset = purpose;
  [_presetPopup selectItemWithTag: purpose];
  const VEExportPurposeSpec *spec = [self selectedSpec];
  [_explanationLabel setStringValue: _(spec->explanation)];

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
      VEProjectSettings *settings = _project.settings;
      int width = settings.width;
      int height = settings.height;
      if (purpose == VEExportPurposeUpright)
        {
          width = 1080;
          height = 1920;
        }
      else if (spec->shortSide > 0
               && (spec->enlarges || MIN(width, height) > spec->shortSide))
        {
          /* By its short side, so that a vertical or square project keeps
           * its shape. */
          double scale = spec->shortSide / (double)MIN(width, height);
          width = EvenSize(width * scale);
          height = EvenSize(height * scale);
        }
      NSInteger kbps = VideoKbps(spec->bitsPerPixel, width, height, settings.fps);
      if (purpose == VEExportPurposeMail)
        [self fitSize: &width height: &height kbps: &kbps
           intoKilobits: kMailKilobits];

      [_widthField setStringValue: [NSString stringWithFormat: @"%d", width]];
      [_heightField setStringValue: [NSString stringWithFormat: @"%d", height]];
      [_fpsField setStringValue: [NSString stringWithFormat: @"%g", settings.fps]];
      [_formatPopup selectItemAtIndex: 0];
      [_codecPopup selectItemAtIndex: 0];
      [_videoBitrateField setStringValue:
        [NSString stringWithFormat: @"%ld", (long)kbps]];
      [_audioBitratePopup selectItemAtIndex: spec->audioIndex];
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
  [_explanationLabel setStringValue: _([self selectedSpec]->explanation)];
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
  if ([format isEqualToString: kFormatWebM]
      && codec != VEExportCodecVP9 && codec != VEExportCodecAV1)
    [_codecPopup selectItemAtIndex: 2];
  else if ([format isEqualToString: kFormatMOV]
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
  if ((isOpen && [format isEqualToString: kFormatMOV])
      || (!isOpen && [format isEqualToString: kFormatWebM]))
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
  return kSoundKbps[[_audioBitratePopup indexOfSelectedItem]];
}

/* In the units the rest of the industry writes them in. */
static NSString *BitrateText(NSInteger kbps)
{
  if (kbps < 1000)
    return [NSString stringWithFormat: @"%ld kbit/s", (long)kbps];
  return [NSString stringWithFormat: @"%.3g Mbit/s", kbps / 1000.0];
}

/* What the purpose means in technical terms; always on screen, so that
 * nobody has to open the settings to know what comes out. */
- (void)updateTechnicalSummary
{
  VEProjectSettings *project = _project.settings;
  BOOL isWebM = [[self selectedFormat] isEqualToString: kFormatWebM]
                && _selectedPreset != VEExportPurposeSound;
  NSString *sound = [NSString stringWithFormat: @"%@ %ld kbit/s, %@",
    isWebM ? @"Opus" : @"AAC", (long)[self soundKbps], kSampleRate];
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

/* The GOP size counts frames; the slider keeps the seconds, because players
 * jump by them whatever the frame rate is. */
- (void)updateGOPSize
{
  NSInteger seconds = (NSInteger)[_gopSlider doubleValue];
  [_gopLabel setStringValue: [NSString stringWithFormat:
    _(@"%ld frames (%ld s)"),
    (long)([_fpsField doubleValue] * seconds), (long)seconds]];
}

/* The largest the file will be. */
- (double)estimatedBytes
{
  double seconds = [_project.timeline totalDuration];
  if (_selectedPreset == VEExportPurposePicture)
    return 4.0 * _project.settings.width * _project.settings.height;
  double kbps = [self soundKbps];
  if (_selectedPreset != VEExportPurposeSound)
    kbps += [_videoBitrateField integerValue];
  return kbps * 1000.0 / 8.0 * seconds;
}

- (NSString *)textForBytes:(double)bytes
{
  double megabytes = bytes / 1000000.0;
  if (megabytes < 1.0)
    return _(@"less than 1 MB");
  if (megabytes < 1000.0)
    return [NSString stringWithFormat: _(@"about %.0f MB"), megabytes];
  return [NSString stringWithFormat: _(@"about %.0f GB"), megabytes / 1000.0];
}

- (void)updateEstimate
{
  [self updateTechnicalSummary];
  [self updateGOPSize];
  double seconds = [_project.timeline totalDuration];
  NSString *length = [self formatTime: seconds];
  NSString *size = [self textForBytes: [self estimatedBytes]];
  NSString *text;
  if (_selectedPreset == VEExportPurposePicture)
    text = size;
  else if (_selectedPreset == VEExportPurposeMail
           && [self estimatedBytes] > kMailKilobits * 1000.0 / 8.0 * 1.02)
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
    path = [[self moviesFolder] stringByAppendingPathComponent: path];
  NSString *extension = [self fileExtension];
  if (![[[path pathExtension] lowercaseString] isEqualToString: extension])
    path = [path stringByAppendingPathExtension: extension];
  return path;
}

- (NSError *)errorWithMessage:(NSString *)message explanation:(NSString *)explanation
{
  return [NSError errorWithDomain: VEMediaEngineErrorDomain
                             code: VEMediaEngineErrorBadSettings
                         userInfo: @{
      NSLocalizedDescriptionKey: message,
      NSLocalizedRecoverySuggestionErrorKey: explanation }];
}

/* Everything that can be known to go wrong before the export starts, in
 * words that say what to do; nil when it can start. Creates the folder. */
- (NSError *)problemWithDestination:(NSString *)path
{
  NSFileManager *fm = [NSFileManager defaultManager];
  if (path == nil)
    return [self errorWithMessage: _(@"The film has no name yet.")
                      explanation: _(@"Type a name under Save As, or click "
                                     @"Choose... to pick a place.")];
  if ([_project.timeline totalDuration] <= 0.0)
    return [self errorWithMessage: _(@"The film is still empty.")
                      explanation: _(@"Add a clip to the timeline first.")];

  if (_selectedPreset != VEExportPurposeSound
      && _selectedPreset != VEExportPurposePicture)
    {
      NSInteger width = [_widthField integerValue];
      NSInteger height = [_heightField integerValue];
      double fps = [_fpsField doubleValue];
      NSInteger kbps = [_videoBitrateField integerValue];
      if (width < 16 || height < 16 || width > 8192 || height > 8192
          || width % 2 != 0 || height % 2 != 0)
        return [self errorWithMessage: _(@"The film cannot have this size.")
                          explanation: _(@"Width and height must be even "
                            @"numbers between 16 and 8192.")];
      if (fps < 1.0 || fps > 240.0)
        return [self errorWithMessage: _(@"The film cannot have this frame rate.")
                          explanation: _(@"Type a number between 1 and 240.")];
      if (kbps < kMinimumVideoKbps || kbps > kMaximumVideoKbps)
        return [self errorWithMessage: _(@"The film cannot have this video bitrate.")
                          explanation: [NSString stringWithFormat:
                            _(@"Type a number between %ld and %ld."),
                            (long)kMinimumVideoKbps, (long)kMaximumVideoKbps]];
    }

  /* The suggested path lies in the Movies folder, which a fresh account
   * does not have yet; the encoder would fail on the missing folder. */
  NSString *folder = [path stringByDeletingLastPathComponent];
  BOOL isFolder = NO;
  if ([fm fileExistsAtPath: path isDirectory: &isFolder] && isFolder)
    return [self errorWithMessage: [NSString stringWithFormat:
                 _(@"%@ is a folder."), [path lastPathComponent]]
                      explanation: _(@"Choose another name for the film.")];
  if (![fm createDirectoryAtPath: folder withIntermediateDirectories: YES
                      attributes: nil error: NULL]
      || ![fm isWritableFileAtPath: folder])
    return [self errorWithMessage: [NSString stringWithFormat:
                 _(@"The folder %@ cannot be written to."), folder]
                      explanation: _(@"Choose another folder, for example "
                        @"the one for films in your home folder.")];

  long long free = [VEExportFinisher freeBytesForPath: path];
  double needed = [self estimatedBytes];
  if (free >= 0 && needed > free)
    return [self errorWithMessage: _(@"There is not enough room on the disk.")
                      explanation: [NSString stringWithFormat:
                        _(@"The film needs %@, the disk has %@ free. Make room, "
                          @"choose another disk or a smaller film."),
                        [self textForBytes: needed], [self textForBytes: free]]];
  return nil;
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

- (NSDictionary *)currentSettings
{
  BOOL soundOnly = _selectedPreset == VEExportPurposeSound;
  double fps = soundOnly ? _project.settings.fps : [_fpsField doubleValue];
  NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithDictionary: @{
    VEExportWidthKey: @([_widthField integerValue]),
    VEExportHeightKey: @([_heightField integerValue]),
    VEExportFPSKey: @(fps),
    VEExportFormatKey: [self containerName],
    VEExportCodecKey: @([self selectedCodec]),
    VEExportVideoBitrateKey: @([_videoBitrateField integerValue]),
    VEExportAudioBitrateKey: @([self soundKbps]),
    VEExportGOPKey: @((NSInteger)(fps * (NSInteger)[_gopSlider doubleValue])),
    VEExportWatermarkEnabledKey: @NO
  }];
  if (soundOnly)
    {
      settings[VEExportAudioOnlyKey] = @YES;
      return settings;
    }

  /* WebM takes no AAC sound. */
  if ([[self selectedFormat] isEqualToString: kFormatWebM])
    settings[VEExportAudioCodecKey] = @"libopus";

  if ([_gpuRadioAuto state] == NSOnState)
    settings[VEExportGpuTypeKey] = @(VEExportGpuTypeAuto);
  else if ([_gpuRadioVAAPI state] == NSOnState)
    settings[VEExportGpuTypeKey] = @(VEExportGpuTypeVAAPI);
  else if ([_gpuRadioNVENC state] == NSOnState)
    settings[VEExportGpuTypeKey] = @(VEExportGpuTypeNVENC);

  NSString *watermark = [_watermarkTextField stringValue];
  if ([_watermarkCheckbox state] == NSOnState && [watermark length] > 0)
    {
      settings[VEExportWatermarkEnabledKey] = @YES;
      /* Browse... puts the picture's path into the field. */
      BOOL isPicture = [watermark isAbsolutePath]
        && [[NSFileManager defaultManager] fileExistsAtPath: watermark];
      settings[isPicture ? VEExportWatermarkImagePathKey
                         : VEExportWatermarkTextKey] = watermark;
      settings[VEExportWatermarkPositionKey] =
        @([_watermarkPositionPopup indexOfSelectedItem]);
      settings[VEExportWatermarkOpacityKey] = @([_watermarkOpacitySlider doubleValue]);
    }
  return settings;
}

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

  if (_selectedPreset == VEExportPurposePicture)
    [self exportPicture];
  else
    [self beginExportWithSettings: [self currentSettings]];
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

- (void)exportPicture
{
  [self showProgressPanel];
  VEMLTEngine *engine = [[[VEMLTEngine alloc] init] autorelease];
  engine.useProxies = NO;
  [engine setPreviewSize: NSMakeSize(_project.settings.width,
                                     _project.settings.height)];
  NSError *error = nil;
  NSData *png = nil;
  if ([engine synchronizeWithProject: _project error: &error])
    {
      NSImage *image = [engine renderFrameAtTime: [self playheadTime]];
      NSBitmapImageRep *rep =
        [NSBitmapImageRep imageRepWithData: [image TIFFRepresentation]];
      png = [rep representationUsingType: NSPNGFileType properties: @{}];
    }
  if (png != nil
      && [png writeToFile: [_outputURL path] options: NSDataWritingAtomic
                    error: &error])
    [self exportDidFinishWithWarning: nil];
  else
    [self exportDidFailWithError: error];
}

- (void)beginExportWithSettings:(NSDictionary *)settings
{
  self.workingPath = [VEExportFinisher workingPathForPath: [_outputURL path]];
  self.exportSettings = settings;
  self.exportStartDate = [NSDate date];
  [self showProgressPanel];

  if ([[VEVoiceRequest requestsOfProject: _project] count] == 0)
    {
      [self renderWithSettings: settings];
      return;
    }
  __block ExportPanel *panel = self;
  _voiceWait = [[VEVoiceWait alloc] initWithProject: _project
    progress: ^(double progress) {
      [panel->_progressBar setDoubleValue: progress * 100.0];
      [panel->_progressLabel setStringValue: [NSString stringWithFormat:
        _(@"Preparing voices... %.0f%%"), floor(progress * 100.0)]];
    }
    completion: ^(NSError *error) {
      [panel voicesDidEndWithError: error];
    }];
  [_voiceWait start];
}

- (void)voicesDidEndWithError:(NSError *)error
{
  [_voiceWait autorelease];
  _voiceWait = nil;
  if (error != nil)
    [self exportDidFailWithError: error];
  else
    [self renderWithSettings: _exportSettings];
}

- (void)renderWithSettings:(NSDictionary *)settings
{
  [_progressBar setDoubleValue: 0.0];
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

  self.exportStartDate = [NSDate date];
  [_exportTask release];
  _exportTask = [[VEExportTask alloc]
    initWithXMLString: xmlString
            outputURL: [NSURL fileURLWithPath: _workingPath]
             settings: settings];

  __block ExportPanel *blockSelf = self;
  _exportTask.completionHandler = ^(NSURL *outputURL, NSError *error) {
    (void)outputURL;
    [blockSelf renderDidEndWithError: error];
  };

  /* An application that quits must not leave half a film behind. */
  [[NSNotificationCenter defaultCenter]
    addObserver: self
       selector: @selector(applicationWillTerminate:)
           name: NSApplicationWillTerminateNotification
         object: nil];

  [_exportTask start];
  self.progressTimer =
    [NSTimer scheduledTimerWithTimeInterval: 0.5
                                     target: self
                                   selector: @selector(updateProgressTimer:)
                                   userInfo: nil
                                    repeats: YES];
}

- (void)removeWorkingFile
{
  if (_workingPath != nil)
    [[NSFileManager defaultManager] removeItemAtPath: _workingPath error: NULL];
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
  (void)notification;
  [self cancelExport];
  [self removeWorkingFile];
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
  double progress = [_exportTask progress];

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

/* The renderer is done; the film still has to be looked at and named. */
- (void)renderDidEndWithError:(NSError *)error
{
  [self stopProgressTimer];
  if (error != nil)
    {
      [self exportDidFailWithError: error];
      return;
    }
  [_progressBar setDoubleValue: 100.0];
  [_progressLabel setStringValue: _(@"Finishing...")];
  [_etaField setStringValue: @""];
  [_cancelButton setEnabled: NO];

  NSString *working = _workingPath;
  NSString *path = [_outputURL path];
  double seconds = [_project.timeline totalDuration];
  NSString *container = _exportSettings[VEExportFormatKey];
  NSMutableArray *chapters = [NSMutableArray array];
  if ([_chaptersCheckbox state] == NSOnState
      && _selectedPreset != VEExportPurposeSound)
    for (VETimelineMarker *marker in _project.timeline.markers)
      [chapters addObject: @{
        @"time": @(marker.time),
        @"label": [marker.label length] > 0 ? marker.label : _(@"Chapter") }];

  VEBackgroundTask *task =
    [VEBackgroundTask taskWithWorkBlock: ^(VEBackgroundTask *running) {
      NSError *warning = nil;
      NSError *failure = nil;
      BOOL done = [VEExportFinisher finishWorkingFile: working
                                                 path: path
                                      expectedSeconds: seconds
                                             chapters: chapters
                                            container: container
                                              warning: &warning
                                                error: &failure];
      running.result = @[ @(done), (id)warning ?: (id)[NSNull null],
                          (id)failure ?: (id)[NSNull null] ];
    }];
  __block ExportPanel *blockSelf = self;
  task.completionHandler = ^(VEBackgroundTask *finished) {
    NSArray *result = finished.result;
    if ([result[0] boolValue])
      [blockSelf exportDidFinishWithWarning:
        result[1] == [NSNull null] ? nil : result[1]];
    else
      [blockSelf exportDidFailWithError: result[2]];
  };
  [task start];
  [task release];
}

- (void)exportEnded
{
  [self stopProgressTimer];
  self.workingPath = nil;
  [[NSNotificationCenter defaultCenter]
    removeObserver: self
              name: NSApplicationWillTerminateNotification
            object: nil];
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
  /* In sight of whoever went on working, who keeps the keyboard. */
  [_progressWindow orderFront: nil];
  if (warning != nil)
    [VEErrorPanel presentMessage: [warning localizedDescription]
                     explanation: _(@"The film itself is complete and can be used.")
                          detail: [warning localizedRecoverySuggestion]];
}

- (void)exportDidFailWithError:(NSError *)error
{
  /* Asked before the unfinished film makes room again. */
  NSError *full = [[error domain] isEqualToString: VEExportFinisherErrorDomain]
                  && [error code] == VEExportFinisherErrorDiskFull
    ? error : [VEExportFinisher diskFullErrorForPath: [_outputURL path]];
  [self removeWorkingFile];
  [self exportEnded];

  /* Back to the settings, to try again or to leave. */
  [_progressWindow close];
  [_exportWindow makeKeyAndOrderFront: nil];
  if ([[error domain] isEqualToString: VEMediaEngineErrorDomain]
      && [error code] == VEMediaEngineErrorCancelled)
    return;

  if (full != nil)
    {
      [VEErrorPanel presentMessage: [full localizedDescription]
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
  if (_voiceWait != nil)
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
  if (![_exportTask isRunning])
    return;
  [_cancelButton setEnabled: NO];
  [_progressLabel setStringValue: _(@"Stopping...")];
  [_exportTask cancel];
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
  for (NSInteger i = 0; i < kPurposeCount; i++)
    {
      if (kPurposes[i].purpose == VEExportPurpose720)
        [[_presetPopup menu] addItem: [NSMenuItem separatorItem]];
      [_presetPopup addItemWithTitle: _(kPurposes[i].title)];
      [[_presetPopup lastItem] setTag: kPurposes[i].purpose];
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

  _summaryLabel = [[self noteWithWidth: mainWidth lines: 1] retain];
  [_summaryLabel setToolTip:
    _(@"What the exported file will be: video codec, resolution, frame rate "
      @"and video bitrate, then audio codec, audio bitrate and sample rate. "
      @"More Settings changes them.")];
  [layout addRowWithLabel: nil controls: @[_summaryLabel]];

  _estimateLabel = [[self noteWithWidth: mainWidth lines: 1] retain];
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

  _formatPopup = [[VEDialogLayout popUpButtonWithItems: @[_(@"MP4"), @"WebM", _(@"QuickTime MOV"), _(@"Matroska MKV")]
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
    [VEDialogLayout transparentLabelWithString: kSampleRate];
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
  _settingsHeight = NSHeight([_settingsTabs frame]) + METRICS_SPACE_16;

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

  [layout finishInWindow: _progressWindow buttons: @[_cancelButton, _playButton]];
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
