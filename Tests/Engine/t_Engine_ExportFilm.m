/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The exported file is the film that the viewer shows, whatever size it is
 * exported at, and carries the watermark that was asked for.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <unistd.h>

#import "Testing.h"
#import "../../Engine/VEExportTask.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEEffectCatalog.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VESubtitle.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "../../Model/VETransitionModel.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

static VEProject *film(int width, int height)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = width;
  project.settings.height = height;
  return project;
}

static VEClip *clipOf(VEProject *project, NSString *path, double seconds)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.durationSeconds = 4.0;
  asset.hasAudio = YES;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = 1.0;
  clip.sourceOut = 1.0 + seconds;
  return clip;
}

static NSData *preview(VEProject *project, double time, int w, int h)
{
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  return VETestEnginePicture(engine, time, w, h);
}

static NSString *exported(VEProject *project, int w, int h,
                          NSDictionary *more)
{
  NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithDictionary:
    @{ VEExportWidthKey: @(w), VEExportHeightKey: @(h) }];
  [settings addEntriesFromDictionary: more ?: @{}];
  NSError *error = nil;
  NSString *path = VETestExport(project, @"film.mp4", settings, &error);
  if (path == nil)
    fprintf(stderr, "no export: %s\n", error.localizedDescription.UTF8String);
  return path;
}

/* Where the bright pixels are, in parts of the frame. */
typedef struct { double left, top, right, bottom; int count; } Box;

static Box brightBox(NSData *picture, int w, int h, int threshold)
{
  Box box = { 1.0, 1.0, 0.0, 0.0, 0 };
  const unsigned char *p = [picture bytes];
  if ([picture length] != (NSUInteger)(w * h * 3))
    return box;
  for (int y = 0; y < h; y++)
    for (int x = 0; x < w; x++)
      if (p[(y * w + x) * 3 + 1] > threshold)
        {
          box.left = MIN(box.left, (double)x / w);
          box.right = MAX(box.right, (x + 1.0) / w);
          box.top = MIN(box.top, (double)y / h);
          box.bottom = MAX(box.bottom, (y + 1.0) / h);
          box.count++;
        }
  return box;
}

static void checkTitles(void)
{
  VEProject *project = film(640, 360);
  VEClip *title = [[VEClip titleClipWithText: @"HHHH" durationSeconds: 1.0]
                    autorelease];
  title.titlePayload = @{ VETitleTextKey: @"HHHH", VETitleFontSizeKey: @60,
                          VETitleColorHexKey: @"#FFFFFF" };
  [[project.timeline trackForKind: VETrackKindTitles] addClip: title];

  Box shown = brightBox(preview(project, 0.5, 640, 360), 640, 360, 128);
  PASS(shown.count > 100, "the viewer shows the title");
  int sizes[][2] = { { 640, 360 }, { 320, 180 }, { 1280, 720 } };
  for (int i = 0; i < 3; i++)
    {
      int w = sizes[i][0], h = sizes[i][1];
      Box box = brightBox(VETestFilePicture(exported(project, w, h, nil), 0.5,
                                            w, h), w, h, 128);
      PASS(box.count > 0
           && fabs(box.left - shown.left) < 0.006
           && fabs(box.right - shown.right) < 0.006
           && fabs(box.top - shown.top) < 0.01
           && fabs(box.bottom - shown.bottom) < 0.01,
           "at %dx%d it is as large and where it was (%.3f-%.3f, not "
           "%.3f-%.3f)", w, h, box.left, box.right, shown.left, shown.right);
    }
  /* In a square the frame is as wide as the text must fit, so the title is
   * as large as the picture it belongs to. */
  Box square = brightBox(VETestFilePicture(exported(project, 360, 360, nil),
                                           0.5, 360, 360), 360, 360, 128);
  PASS(fabs((square.right - square.left) - (shown.right - shown.left)) < 0.02,
       "and in a square it takes the same part of the width (%.3f, %.3f)",
       square.right - square.left, shown.right - shown.left);
}

static VEEffect *effect(NSString *effectID, NSDictionary *values)
{
  VEEffect *made = [VEEffectCatalog freshEffectWithID: effectID];
  for (NSString *name in values)
    [made setNumber: [values[name] doubleValue] forParameterNamed: name];
  return made;
}

/* Whether an export at half the size shows and plays what the viewer
 * does, at four moments and in two stretches of sound. */
static void compare(VEProject *project, const double *times, double early,
                    double later)
{
  NSString *half = exported(project, 320, 180, nil);
  for (int i = 0; i < 4; i++)
    {
      double difference = VETestPictureDifference(
        VETestFilePicture(half, times[i], 320, 180),
        preview(project, times[i], 320, 180));
      PASS(difference < 4.0, "an export at half the size shows the same at "
           "%.1f s (%.2f)", times[i], difference);
    }

  VETestSound sound = VETestFileSound(half);
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  for (int i = 0; i < 2; i++)
    {
      double from = i ? later : early;
      /* From the start, because a changed speed needs a run-up. */
      VETestSound all = VETestEngineSound(engine, 0.0, from + 0.2, 0);
      VETestSound heard = VETestPartOfSound(all, from, 0.1);
      double a = VETestLevel(heard);
      VETestSound part = VETestPartOfSound(sound, from, 0.1);
      double b = VETestLevel(part);
      PASS(a > 0.01 && fabs(a - b) < 0.06 * a + 0.002,
           "and sounds the same at %.1f s (%.3f, %.3f)", from, a, b);
      VETestFreeSound(heard);
      VETestFreeSound(all);
      VETestFreeSound(part);
    }
  VETestFreeSound(sound);
}

/* Settings in pixels, files the engine writes, a move and a mix at once. */
static void checkSettings(void)
{
  VEProject *project = film(640, 360);
  VEClip *first = clipOf(project, VETestToneMP4(), 1.4);
  VEClip *second = clipOf(project, VETestCornersMP4(), 1.4);
  [first.effects addObject: effect(@"blur", @{ @"radius": @12.0 })];
  [first.effects addObject: effect(@"resize",
                                   @{ @"width": @480, @"height": @270 })];
  [first.positionXKeyframes setValue: 0.0 atTime: 0.0];
  [first.positionXKeyframes setValue: 100.0 atTime: 1.0];
  second.flipHorizontal = YES;
  second.fadeOutSeconds = 0.5;
  VETransitionModel *wipe =
    [VETransitionModel transitionWithID: VETransitionWipeLeft
                        durationSeconds: 0.4];
  first.transitionOut = wipe;
  [wipe release];
  [project.timeline appendClipsToMain: @[ first, second ]];
  [project.timeline packMainTrack];
  project.subtitles =
    @[ [VESubtitle subtitleWithStart: 1.6 end: 2.4 text: @"HHHHHHHHHH"] ];

  compare(project, (double[]){ 0.2, 0.8, 1.2, 2.0 }, 0.52, 2.08);
}

/* Changed speed, a cut-off picture, sound that changes and a title that
 * comes up over a half transparent background. */
static void checkMoreSettings(void)
{
  VEProject *project = film(640, 360);
  VEClip *fast = clipOf(project, VETestToneMP4(), 2.0);
  fast.speed = 2.0;
  fast.reversed = YES;
  [fast.effects addObject: effect(@"crop", @{ @"left": @30.0 })];
  [fast.volumeKeyframes setValue: 1.0 atTime: 0.0];
  [fast.volumeKeyframes setValue: 0.2 atTime: 1.0];
  VEClip *turned = clipOf(project, VETestCornersMP4(), 1.4);
  turned.rotationDegrees = 90.0;
  turned.volume = 0.5;
  turned.autoMotionPreset = VEAutoMotionPresetSlowZoomIn;
  [project.timeline appendClipsToMain: @[ fast, turned ]];
  VEClip *title = [[VEClip titleClipWithText: @"" durationSeconds: 2.0]
                    autorelease];
  title.titlePayload = @{ VETitleTextKey: @"Title", VETitleFontSizeKey: @80,
    VETitleColorHexKey: @"#FFFFFF",
    VETitleBackgroundColorHexKey: @"#004080", VETitleBackgroundAlphaKey: @0.5,
    VETitleAnimationDurationKey: @1.0, VETitleFadeInSecondsKey: @0.4 };
  [[project.timeline trackForKind: VETrackKindTitles] addClip: title];
  compare(project, (double[]){ 0.2, 0.6, 1.2, 2.2 }, 0.52, 2.0);
}

static Box markOf(NSDictionary *watermark, int threshold)
{
  NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithDictionary:
    @{ VEExportWatermarkEnabledKey: @YES }];
  [settings addEntriesFromDictionary: watermark];
  VEProject *project = film(640, 360);
  VEClip *black = [[VEClip titleClipWithText: @"" durationSeconds: 0.4]
                    autorelease];
  VEClip *next = [[VEClip titleClipWithText: @"" durationSeconds: 0.4]
                   autorelease];
  VETransitionModel *dissolve =
    [VETransitionModel transitionWithID: VETransitionDissolve
                        durationSeconds: 0.1];
  black.transitionOut = dissolve;
  [dissolve release];
  [project.timeline appendClipsToMain: @[ black, next ]];
  [project.timeline packMainTrack];
  return brightBox(VETestFilePicture(exported(project, 640, 360, settings),
                                     0.2, 640, 360), 640, 360, threshold);
}

static void checkWatermark(void)
{
  NSDictionary *right = @{ VEExportWatermarkTextKey: @"Draft & <copy>",
    VEExportWatermarkPositionKey: @(VEExportWatermarkPositionBottomRight),
    VEExportWatermarkOpacityKey: @1.0 };
  Box mark = markOf(right, 128);
  PASS(mark.count > 50 && mark.left > 0.5 && mark.right > 0.9
       && mark.right < 1.0 && mark.top > 0.85 && mark.bottom < 1.0,
       "a text is at the bottom right (%d pixels, %.2f-%.2f, %.2f-%.2f)",
       mark.count, mark.left, mark.right, mark.top, mark.bottom);

  NSMutableDictionary *other = [[right mutableCopy] autorelease];
  other[VEExportWatermarkOpacityKey] = @0.3;
  Box faint = markOf(other, 128);
  Box seen = markOf(other, 45);
  PASS(faint.count == 0 && seen.count > 50,
       "at a low opacity it is there but faint (%d, %d)", faint.count,
       seen.count);

  other = [[right mutableCopy] autorelease];
  other[VEExportWatermarkTextKey] = @"D";
  other[VEExportWatermarkPositionKey] = @(VEExportWatermarkPositionTopLeft);
  Box small = markOf(other, 128);
  PASS(small.count > 5 && small.count < mark.count / 3 && small.right < 0.2
       && small.bottom < 0.15, "a shorter one at the top left (%d pixels)",
       small.count);

  other[VEExportWatermarkPositionKey] = @(VEExportWatermarkPositionCenter);
  Box middle = markOf(other, 128);
  PASS(fabs((middle.left + middle.right) / 2.0 - 0.5) < 0.02
       && fabs((middle.top + middle.bottom) / 2.0 - 0.5) < 0.04,
       "and one in the middle");

  /* A white square, 100 pixels wide. */
  NSString *path =
    [VETestFixtureDir() stringByAppendingPathComponent: @"mark.png"];
  system([[NSString stringWithFormat: @"ffmpeg -v error -y -f lavfi -i "
    @"color=white:s=100x100 -frames:v 1 '%@'", path] UTF8String]);
  Box image = markOf(@{ VEExportWatermarkImagePathKey: path,
    VEExportWatermarkPositionKey: @(VEExportWatermarkPositionTopRight),
    VEExportWatermarkOpacityKey: @1.0 }, 128);
  PASS(image.left > 0.8 && fabs(image.right - 0.97) < 0.01
       && fabs(image.top - 0.03) < 0.01 && fabs(image.bottom - 0.23) < 0.01,
       "an image is a fifth of the frame high (%.2f-%.2f, %.2f-%.2f)",
       image.left, image.right, image.top, image.bottom);
}

/* What this program's engines and exports have in the temporary
 * directory. */
static NSSet<NSString *> *files(void)
{
  NSMutableSet<NSString *> *found = [NSMutableSet set];
  for (NSString *name in [[NSFileManager defaultManager]
         contentsOfDirectoryAtPath: NSTemporaryDirectory() error: NULL])
    if ([name hasPrefix: @"VideoEdit-"]
        && [name rangeOfString: [NSString stringWithFormat: @"-%d-",
                                          getpid()]].length > 0)
      [found addObject: name];
  return found;
}

/* Square pixels, whole pictures, high definition colours and the rate that
 * was asked for: what the graph says, not what melt starts with. */
static void checkFormat(void)
{
  VEProject *project = film(320, 180);
  project.settings.fps = 25.0;
  [project.timeline appendClipsToMain:
    @[ clipOf(project, VETestToneMP4(), 2.0) ]];
  double rates[] = { 25.0, 30.0, 29.97 };
  NSString *shown[] = { @"25/1", @"30/1", @"30000/1001" };
  for (int i = 0; i < 3; i++)
    {
      NSString *path = exported(project, 640, 360,
                                @{ VEExportFPSKey: @(rates[i]) });
      FILE *probe = popen([[NSString stringWithFormat: @"ffprobe -v error "
        @"-select_streams v -show_entries stream=width,height,"
        @"sample_aspect_ratio,field_order,color_space,r_frame_rate:"
        @"format=duration -of csv=p=0 '%@' | tr '\\n' ','", path]
        UTF8String], "r");
      char line[256] = "";
      fgets(line, sizeof(line), probe);
      pclose(probe);
      NSArray<NSString *> *said =
        [@(line) componentsSeparatedByString: @","];
      NSString *format = [[said subarrayWithRange:
        NSMakeRange(0, MIN([said count], (NSUInteger)6))]
        componentsJoinedByString: @","];
      NSString *expected = [NSString stringWithFormat:
        @"640,360,1:1,bt709,progressive,%@", shown[i]];
      PASS_EQUAL(format, expected, "the file is what was asked for");
      double seconds = [said count] > 6 ? [said[6] doubleValue] : 0.0;
      PASS(fabs(seconds - 2.0) < 0.08, "and as long as the film (%.2f s)",
           seconds);
    }
}

/* What ffprobe says about the picture of a file. */
static NSString *said(NSString *path, NSString *entries)
{
  FILE *probe = popen([[NSString stringWithFormat: @"ffprobe -v error "
    @"-select_streams v -show_entries stream=%@ -of csv=p=0 '%@'", entries,
    path] UTF8String], "r");
  char line[256] = "";
  fgets(line, sizeof(line), probe);
  pclose(probe);
  return [@(line) stringByTrimmingCharactersInSet:
           [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* Recorded windows have any even height. Interlaced H.264 needs one that can
 * be divided by four; the film is progressive, and so is its trial. */
static void checkWindowSize(void)
{
  VEProject *project = film(780, 338);
  [project.timeline appendClipsToMain:
    @[ clipOf(project, VETestToneMP4(), 1.0) ]];
  NSString *path = exported(project, 780, 338, nil);
  NSString *format = path == nil ? @"no file"
    : said(path, @"codec_name,width,height,field_order");
  PASS_EQUAL(format, @"h264,780,338,progressive",
             "a film of the size of a window can be exported");
}

/* Many players open H.265 in MP4 and MOV only under the name hvc1. */
static void checkHEVCTag(void)
{
  VEProject *project = film(320, 180);
  [project.timeline appendClipsToMain:
    @[ clipOf(project, VETestToneMP4(), 0.4) ]];
  for (NSString *format in @[ @"mp4", @"mov" ])
    PASS_EQUAL(said(exported(project, 320, 180,
                 @{ VEExportCodecKey: @(VEExportCodecH265),
                    VEExportFormatKey: format }), @"codec_tag_string"),
               @"hvc1", "H.265 in %s is tagged hvc1", [format UTF8String]);
  PASS_EQUAL(said(exported(project, 320, 180, @{ VEExportFormatKey: @"mp4" }),
                  @"codec_tag_string"), @"avc1", "and H.264 is avc1");
}

/* A picture that could take any number of bits keeps to its bitrate, also
 * in a film too short for an average. */
static void checkBitrate(void)
{
  NSString *noise =
    [VETestFixtureDir() stringByAppendingPathComponent: @"noise.mp4"];
  VETestRunShell([NSString stringWithFormat: @"ffmpeg -v error -y -f lavfi "
    @"-i testsrc2=s=640x360:r=25,noise=alls=40:allf=t -t 4 -c:v libx264 "
    @"-preset ultrafast -pix_fmt yuv420p '%@'", noise]);
  VEProject *project = film(640, 360);
  [project.timeline appendClipsToMain: @[ clipOf(project, noise, 3.0) ]];
  NSDictionary *codecs = @{ @"H.264": @(VEExportCodecH264),
    @"H.265": @(VEExportCodecH265), @"VP9": @(VEExportCodecVP9) };
  for (NSString *name in codecs)
    {
      NSString *path = exported(project, 640, 360, @{
        VEExportCodecKey: codecs[name],
        VEExportFormatKey: @"mp4", VEExportVideoBitrateKey: @1000,
        VETestTimeoutKey: @120 });
      double rate = [said(path, @"bit_rate") doubleValue] / 1000.0;
      PASS(rate > 500.0 && rate < 1300.0,
           "three seconds of %s noise at 1000 kbit/s take %.0f",
           [name UTF8String], rate);
    }
}

static void checkAV1(void)
{
  VEProject *project = film(320, 180);
  [project.timeline appendClipsToMain:
    @[ clipOf(project, VETestToneMP4(), 1.0) ]];
  NSDate *start = [NSDate date];
  NSString *path = exported(project, 320, 180,
                            @{ VEExportCodecKey: @(VEExportCodecAV1),
                               VEExportVideoBitrateKey: @1000 });
  double seconds = -[start timeIntervalSinceNow];
  PASS(path != nil && VETestFilePicture(path, 0.5, 160, 90) != nil,
       "AV1 is written (%.1f s for one second of film)", seconds);
}

/* What Lift Range leaves on the storyline. */
static void checkGap(void)
{
  VEProject *project = film(320, 180);
  VEClip *gap = [[VEClip gapWithDuration: 1.0] autorelease];
  [project.timeline appendClipsToMain:
    @[ clipOf(project, VETestToneMP4(), 1.0), gap,
       clipOf(project, VETestToneMP4(), 1.0) ]];
  NSString *path = exported(project, 320, 180, nil);
  double times[] = { 0.5, 1.5, 2.5 };
  double light[3], loud[3];
  VETestSound sound = VETestFileSound(path);
  for (int i = 0; i < 3; i++)
    {
      NSData *picture = VETestFilePicture(path, times[i], 160, 90);
      const unsigned char *p = [picture bytes];
      double sum = 0.0;
      for (NSUInteger j = 0; j < [picture length]; j++)
        sum += p[j];
      light[i] = [picture length] > 0 ? sum / [picture length] : -1.0;
      loud[i] = VETestLevel(VETestPartOfSound(sound, times[i] - 0.3, 0.6));
    }
  VETestFreeSound(sound);
  PASS(light[1] >= 0.0 && light[1] < 3.0 && light[0] > 20.0 && light[2] > 20.0,
       "a gap in the film is black in the file, what is around it is not "
       "(%.1f, %.1f, %.1f)", light[0], light[1], light[2]);
  PASS(loud[0] > 0.05 && loud[2] > 0.05 && loud[1] < 0.0005,
       "and silent (%.4f, %.4f, %.4f)", loud[0], loud[1], loud[2]);
  double length = [said(path, @"duration") doubleValue];
  PASS(fabs(length - 3.0) < 0.1, "and as long as it was (%.2f s)", length);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VETestFixtureDir();
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  checkFormat();
  checkWindowSize();
  checkTitles();
  checkSettings();
  checkMoreSettings();
  checkWatermark();
  checkHEVCTag();
  checkBitrate();
  checkAV1();
  checkGap();
  [pool release];
  NSSet<NSString *> *left = files();
  PASS([left count] == 0, "an export leaves nothing behind (%s)",
       [[left allObjects] componentsJoinedByString: @" "].UTF8String);
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
