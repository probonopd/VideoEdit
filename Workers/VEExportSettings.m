/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEExportSettings.h"
#import "VEClip.h"
#import "VEExportFinisher.h"
#import "VEExportTask.h"
#import "VEInputEvents.h"
#import "VEMediaAsset.h"
#import "VEMediaEngine.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VETrack.h"

NSString * const VEExportFormatMP4 = @"mp4";
NSString * const VEExportFormatWebM = @"webm";
NSString * const VEExportFormatMOV = @"mov";
NSString * const VEExportFormatMKV = @"mkv";
static NSString * const kFormatSound = @"m4a";
static NSString * const kFormatPicture = @"png";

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
  /* How much time x264 takes for a frame, nil for all the time it wants
   * (its preset "medium"). Measured on Full HD at the bitrate of the
   * purpose, against medium at the same file size: "faster" costs 0.3 dB
   * of SSIM (0.4 to 0.7 dB PSNR) on a grainy and on a clean picture for a
   * fifth less processor time; "veryfast" halves the time and costs 0.8 dB
   * (0.9 dB PSNR) on grain, and on a screen with text it stays above
   * 51 dB PSNR. So what is kept or squeezed into a mail is encoded
   * as carefully as ever, what goes to a web site a little faster, and a
   * screen recording, which is flat and sharp, much faster. */
  NSString *preset;
} VEExportPurposeSpec;

static const VEExportPurposeSpec kPurposes[] = {
  { VEExportPurposeBest, @"Best Quality",
    @"The film as large as the project, with hardly any loss. For keeping, "
    @"for a television or for working on it further.", 0, NO, 0.20, 3, nil },
  { VEExportPurposeWeb, @"Web",
    @"Plays in every browser and is accepted by every video site.",
    1080, NO, 0.12, 1, @"faster" },
  { VEExportPurposeScreen, @"Screen Recording",
    @"Keeps every pixel of the project, so that text stays sharp, in a "
    @"small file.", 0, NO, 0.10, 1, @"veryfast" },
  { VEExportPurposeUpright, @"Vertical Video 9:16",
    @"Fills the screen of a phone held upright. A film that is wider than "
    @"high gets black bars above and below.", 1080, YES, 0.12, 1, @"faster" },
  { VEExportPurposeMail, @"Small Enough to Mail",
    @"Stays under the 25 MB most mail services accept. The longer the film, "
    @"the smaller the picture.", 720, NO, 0.10, 0, nil },
  { VEExportPurposeSound, @"Audio Only",
    @"Only what is heard, as an M4A file for a phone or a music player.",
    0, NO, 0, 2, nil },
  { VEExportPurposePicture, @"Still Image",
    @"The frame at the playhead, as a PNG file.", 0, NO, 0, 0, nil },
  { VEExportPurpose720, @"HD 720p",
    @"For older televisions and players.", 720, YES, 0.15, 1, @"faster" },
  { VEExportPurpose1080, @"Full HD 1080p",
    @"For televisions, projectors and discs.", 1080, YES, 0.15, 1, @"faster" },
  { VEExportPurpose2160, @"4K 2160p",
    @"For large screens. Only sharper when the shots are 4K as well.",
    2160, YES, 0.12, 1, @"faster" },
  { VEExportPurposeCustom, @"Custom",
    @"Container, codec, resolution and bitrate as set below.", 0, NO, 0, 1, nil },
};
static const NSInteger kPurposeCount = sizeof(kPurposes) / sizeof(kPurposes[0]);

/* Mail grows by more than a third on its way, so 18 MB arrive as 25. */
static const double kMailKilobits = 18.0 * 8000.0;
static const NSInteger kSoundKbps[] = { 128, 192, 256, 320 };
static const NSInteger kMinimumVideoKbps = 150;
static const NSInteger kMaximumVideoKbps = 100000;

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

@implementation VEExportSettings

static const VEExportPurposeSpec *SpecOf(VEExportPurpose purpose)
{
  for (NSInteger i = 0; i < kPurposeCount; i++)
    if (kPurposes[i].purpose == purpose)
      return &kPurposes[i];
  [NSException raise: NSInvalidArgumentException
              format: @"There is no export purpose %ld", (long)purpose];
  return NULL;
}

+ (NSArray<NSNumber *> *)purposes
{
  NSMutableArray<NSNumber *> *purposes = [NSMutableArray array];
  for (NSInteger i = 0; i < kPurposeCount; i++)
    [purposes addObject: @(kPurposes[i].purpose)];
  return purposes;
}

+ (NSString *)moviesFolder
{
  NSArray *movies = NSSearchPathForDirectoriesInDomains(
    NSMoviesDirectory, NSUserDomainMask, YES);
  if ([movies count] == 0)
    [NSException raise: NSInternalInconsistencyException
                format: @"There is no Movies folder to export to"];
  return [movies firstObject];
}

+ (NSString *)titleOfPurpose:(VEExportPurpose)purpose
{
  return SpecOf(purpose)->title;
}

+ (NSString *)explanationOfPurpose:(VEExportPurpose)purpose
{
  return SpecOf(purpose)->explanation;
}

+ (BOOL)isScreenRecording:(VEProject *)project
{
  double recorded = 0.0, all = 0.0;
  for (VEClip *clip in project.timeline.mainTrack.clips)
    {
      NSString *path = clip.assetID == nil ? nil
        : [[project assetWithID: clip.assetID].fileURL path];
      all += clip.timelineDuration;
      if (path != nil && [[NSFileManager defaultManager] isReadableFileAtPath:
                           [VEInputEvents pathForRecording: path]])
        recorded += clip.timelineDuration;
    }
  return recorded > all / 2.0;
}

+ (BOOL)hasNamedMarkers:(VEProject *)project
{
  for (VETimelineMarker *marker in project.timeline.markers)
    if ([marker.label length] > 0)
      return YES;
  return NO;
}

+ (NSArray<NSNumber *> *)audioBitrates
{
  NSMutableArray<NSNumber *> *rates = [NSMutableArray array];
  for (size_t i = 0; i < sizeof(kSoundKbps) / sizeof(kSoundKbps[0]); i++)
    [rates addObject: @(kSoundKbps[i])];
  return rates;
}

+ (NSString *)sampleRateText
{
  return @"48 kHz";
}

+ (NSString *)textForBytes:(double)bytes
{
  double megabytes = bytes / 1000000.0;
  if (megabytes < 1.0)
    return _(@"less than 1 MB");
  if (megabytes < 1000.0)
    return [NSString stringWithFormat: _(@"about %.0f MB"), megabytes];
  return [NSString stringWithFormat: _(@"about %.0f GB"), megabytes / 1000.0];
}

#pragma mark - From a purpose

/* Smaller and at a lower bitrate, until the film stays below a number of
 * kilobits: the picture gets smaller before it falls apart. */
- (void)fitProject:(VEProject *)project intoKilobits:(double)kilobits
{
  double seconds = MAX([project.timeline totalDuration], 1.0);
  double available = kilobits / seconds - kSoundKbps[0];
  double shape = MAX(_width, _height) / (double)MIN(_width, _height);
  NSInteger shortSide = MIN(_width, _height);
  static const int sizes[] = { 720, 540, 480, 360, 240 };
  for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++)
    {
      double needed = 0.05 * sizes[i] * sizes[i] * shape * _fps / 1000.0;
      shortSide = MIN(shortSide, sizes[i]);
      if (needed <= available)
        break;
    }
  double scale = shortSide / (double)MIN(_width, _height);
  _width = EvenSize(_width * scale);
  _height = EvenSize(_height * scale);
  _videoKbps = MAX(kMinimumVideoKbps, MIN(_videoKbps, (NSInteger)available));
}

+ (instancetype)settingsForPurpose:(VEExportPurpose)purpose
                           project:(VEProject *)project
{
  if (project == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"Export presets need the project to export"];
  const VEExportPurposeSpec *spec = SpecOf(purpose);
  VEExportSettings *settings = [[[self alloc] init] autorelease];
  int width = project.settings.width;
  int height = project.settings.height;
  if (purpose == VEExportPurposeUpright)
    {
      width = 1080;
      height = 1920;
    }
  else if (spec->shortSide > 0
           && (spec->enlarges || MIN(width, height) > spec->shortSide))
    {
      /* By its short side, so that a vertical or square project keeps its
       * shape. */
      double scale = spec->shortSide / (double)MIN(width, height);
      width = EvenSize(width * scale);
      height = EvenSize(height * scale);
    }
  settings.purpose = purpose;
  settings.width = width;
  settings.height = height;
  settings.fps = project.settings.fps;
  settings.videoKbps =
    VideoKbps(spec->bitsPerPixel, width, height, project.settings.fps);
  settings.audioKbps = kSoundKbps[spec->audioIndex];
  if (purpose == VEExportPurposeMail)
    [settings fitProject: project intoKilobits: kMailKilobits];
  return settings;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _format = [VEExportFormatMP4 copy];
      _codec = VEExportCodecH264;
      _gopSeconds = 2;
      _gpuType = VEExportGpuTypeAuto;
      _watermarkPosition = VEExportWatermarkPositionBottomRight;
      _watermarkOpacity = 0.7;
    }
  return self;
}

- (void)dealloc
{
  [_format release];
  [_watermark release];
  [super dealloc];
}

#pragma mark - What follows

- (BOOL)isFilm
{
  return _purpose != VEExportPurposeSound
         && _purpose != VEExportPurposePicture;
}

- (NSString *)fileExtension
{
  if (_purpose == VEExportPurposeSound)
    return kFormatSound;
  if (_purpose == VEExportPurposePicture)
    return kFormatPicture;
  return _format;
}

- (NSString *)containerName
{
  NSString *extension = [self fileExtension];
  if ([extension isEqualToString: VEExportFormatMKV])
    return @"matroska";
  if ([extension isEqualToString: kFormatSound])
    return @"ipod";
  return extension;
}

- (double)estimatedBytesForProject:(VEProject *)project
{
  if (_purpose == VEExportPurposePicture)
    return 4.0 * project.settings.width * project.settings.height;
  double kbps = _audioKbps + ([self isFilm] ? _videoKbps : 0);
  return kbps * 1000.0 / 8.0 * [project.timeline totalDuration];
}

- (BOOL)isTooLargeToMail:(VEProject *)project
{
  return [self estimatedBytesForProject: project]
         > kMailKilobits * 1000.0 / 8.0 * 1.02;
}

- (NSArray<NSDictionary *> *)chaptersOfProject:(VEProject *)project
{
  NSMutableArray<NSDictionary *> *chapters = [NSMutableArray array];
  if (_includesChapters && [self isFilm])
    for (VETimelineMarker *marker in project.timeline.markers)
      [chapters addObject: @{
        @"time": @(marker.time),
        @"label": [marker.label length] > 0 ? marker.label : _(@"Chapter") }];
  return chapters;
}

/* The preset of the purpose holds for its codec and at its bitrate. With
 * less for every pixel a faster encoder shows; then it takes its time. */
- (NSString *)encoderPreset
{
  const VEExportPurposeSpec *spec = SpecOf(_purpose);
  if (spec->preset == nil || _codec != VEExportCodecH264
      || _videoKbps < VideoKbps(spec->bitsPerPixel, (int)_width,
                                (int)_height, _fps))
    return nil;
  return spec->preset;
}

- (NSDictionary *)taskSettingsForProject:(VEProject *)project
{
  BOOL soundOnly = _purpose == VEExportPurposeSound;
  double fps = soundOnly ? project.settings.fps : _fps;
  NSMutableDictionary *settings =
    [NSMutableDictionary dictionaryWithDictionary: @{
      VEExportWidthKey: @(_width),
      VEExportHeightKey: @(_height),
      VEExportFPSKey: @(fps),
      VEExportFormatKey: [self containerName],
      VEExportCodecKey: @(_codec),
      VEExportVideoBitrateKey: @(_videoKbps),
      VEExportAudioBitrateKey: @(_audioKbps),
      VEExportGOPKey: @((NSInteger)(fps * _gopSeconds)),
      VEExportWatermarkEnabledKey: @NO }];
  if (soundOnly)
    {
      settings[VEExportAudioOnlyKey] = @YES;
      return settings;
    }

  /* WebM takes no AAC sound. */
  if ([_format isEqualToString: VEExportFormatWebM])
    settings[VEExportAudioCodecKey] = @"libopus";
  settings[VEExportGpuTypeKey] = @(_gpuType);
  if ([self encoderPreset] != nil)
    settings[VEExportEncoderPresetKey] = [self encoderPreset];

  if ([_watermark length] > 0)
    {
      settings[VEExportWatermarkEnabledKey] = @YES;
      BOOL isPicture = [_watermark isAbsolutePath]
        && [[NSFileManager defaultManager] fileExistsAtPath: _watermark];
      settings[isPicture ? VEExportWatermarkImagePathKey
                         : VEExportWatermarkTextKey] = _watermark;
      settings[VEExportWatermarkPositionKey] = @(_watermarkPosition);
      settings[VEExportWatermarkOpacityKey] = @(_watermarkOpacity);
    }
  return settings;
}

#pragma mark - What can go wrong

- (NSError *)errorWithMessage:(NSString *)message explanation:(NSString *)explanation
{
  return [NSError errorWithDomain: VEMediaEngineErrorDomain
                             code: VEMediaEngineErrorBadSettings
                         userInfo: @{
      NSLocalizedDescriptionKey: message,
      NSLocalizedRecoverySuggestionErrorKey: explanation }];
}

- (NSError *)problemWithPath:(NSString *)path project:(VEProject *)project
{
  NSFileManager *fm = [NSFileManager defaultManager];
  if (path == nil)
    return [self errorWithMessage: _(@"The film has no name yet.")
                      explanation: _(@"Type a name under Save As, or click "
                                     @"Choose... to pick a place.")];
  if ([project.timeline totalDuration] <= 0.0)
    return [self errorWithMessage: _(@"The film is still empty.")
                      explanation: _(@"Add a clip to the timeline first.")];

  if ([self isFilm])
    {
      if (_width < 16 || _height < 16 || _width > 8192 || _height > 8192
          || _width % 2 != 0 || _height % 2 != 0)
        return [self errorWithMessage: _(@"The film cannot have this size.")
                          explanation: _(@"Width and height must be even "
                            @"numbers between 16 and 8192.")];
      if (_fps < 1.0 || _fps > 240.0)
        return [self errorWithMessage: _(@"The film cannot have this frame rate.")
                          explanation: _(@"Type a number between 1 and 240.")];
      if (_videoKbps < kMinimumVideoKbps || _videoKbps > kMaximumVideoKbps)
        return [self errorWithMessage: _(@"The film cannot have this video bitrate.")
                          explanation: [NSString stringWithFormat:
                            _(@"Type a number between %ld and %ld."),
                            (long)kMinimumVideoKbps, (long)kMaximumVideoKbps]];
    }

  NSString *folder = [path stringByDeletingLastPathComponent];
  BOOL isFolder = NO;
  if ([fm fileExistsAtPath: path isDirectory: &isFolder] && isFolder)
    return [self errorWithMessage: [NSString stringWithFormat:
                 _(@"%@ is a folder."), [path lastPathComponent]]
                      explanation: _(@"Choose another name for the film.")];
  /* The suggested path lies in the Movies folder, which a fresh account
   * does not have yet; the encoder would fail on the missing folder. */
  if ([[folder stringByStandardizingPath] isEqualToString:
         [[VEExportSettings moviesFolder] stringByStandardizingPath]])
    [fm createDirectoryAtPath: folder withIntermediateDirectories: YES
                   attributes: nil error: NULL];
  if (![fm fileExistsAtPath: folder isDirectory: &isFolder] || !isFolder)
    return [self errorWithMessage: [NSString stringWithFormat:
                 _(@"The folder %@ does not exist."), folder]
                      explanation: _(@"Choose another folder, for example "
                        @"the one for films in your home folder.")];
  if (![fm isWritableFileAtPath: folder])
    return [self errorWithMessage: [NSString stringWithFormat:
                 _(@"The folder %@ cannot be written to."), folder]
                      explanation: _(@"Choose another folder, for example "
                        @"the one for films in your home folder.")];

  long long free = [VEExportFinisher freeBytesForPath: path];
  double needed = [self estimatedBytesForProject: project];
  if (free >= 0 && needed > free)
    return [self errorWithMessage: _(@"There is not enough room on the disk.")
                      explanation: [NSString stringWithFormat:
                        _(@"The film needs %@, the disk has %@ free. Make room, "
                          @"choose another disk or a smaller film."),
                        [VEExportSettings textForBytes: needed],
                        [VEExportSettings textForBytes: free]]];
  return nil;
}

@end
