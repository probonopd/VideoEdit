/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Every setting of a clip is seen or heard, in the direction and by the
 * amount it says. A property that MLT does not know is ignored without a
 * word, so nothing but the picture and the sound can prove a setting.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEDuckingEffect.h"
#import "../../Model/VEEffectCatalog.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

enum { W = 160, H = 90 };

static VEProject *film(void)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 320;
  project.settings.height = 180;
  return project;
}

static VEClip *clipOf(VEProject *project, NSString *path)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.durationSeconds = 4.0;
  asset.hasAudio = YES;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  /* Not from the start of the file, because that is where a mistake in
   * counting frames does not show. */
  clip.sourceIn = 1.0;
  clip.sourceOut = 3.0;
  return clip;
}

/* A film of one two second clip, changed as the block says. */
static VEMLTEngine *showing(NSString *path, void (^change)(VEClip *clip))
{
  VEProject *project = film();
  VEClip *clip = clipOf(project, path);
  if (change != NULL)
    change(clip);
  [project.timeline appendClipsToMain: @[ clip ]];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    fprintf(stderr, "not built: %s\n", error.localizedDescription.UTF8String);
  return engine;
}

/* The film's colour at a place given in parts of the frame. */
static char colourAt(NSData *picture, double x, double y)
{
  if ([picture length] != W * H * 3)
    return '?';
  const unsigned char *p = (const unsigned char *)[picture bytes]
    + ((int)(y * H) * W + (int)(x * W)) * 3;
  BOOL r = p[0] > 110, g = p[1] > 110, b = p[2] > 110;
  if (r && g && b) return 'W';
  if (r && g) return 'Y';
  if (r) return 'R';
  if (g) return 'G';
  if (b) return 'B';
  return p[0] < 40 && p[1] < 40 && p[2] < 40 ? '.' : '?';
}

/* The four corners' colours, row by row. */
static NSString *corners(VEMLTEngine *engine, double time, double inset)
{
  NSData *picture = VETestEnginePicture(engine, time, W, H);
  return [NSString stringWithFormat: @"%c%c%c%c",
    colourAt(picture, inset, inset), colourAt(picture, 1.0 - inset, inset),
    colourAt(picture, inset, 1.0 - inset),
    colourAt(picture, 1.0 - inset, 1.0 - inset)];
}

static double brightness(VEMLTEngine *engine, double time)
{
  NSData *picture = VETestEnginePicture(engine, time, W, H);
  const unsigned char *p = [picture bytes];
  double sum = 0.0;
  for (NSUInteger i = 0; i < [picture length]; i++)
    sum += p[i];
  return [picture length] > 0 ? sum / [picture length] : -1.0;
}

/* The level of the tone between two moments. */
static double levelIn(VEMLTEngine *engine, double from, double to)
{
  VETestSound sound = VETestEngineSound(engine, from, to - from, 0);
  double level = VETestLevel(sound);
  VETestFreeSound(sound);
  return level;
}

static double decibels(double level, double against)
{
  return 20.0 * log10(MAX(level, 1e-12) / against);
}

static void checkSoundLevel(const char *what, double expected, double from,
                            double to, void (^change)(VEClip *clip))
{
  double plain = levelIn(showing(VETestToneMP4(), NULL), from, to);
  double heard = decibels(levelIn(showing(VETestToneMP4(), change), from, to),
                          plain);
  PASS(fabs(heard - expected) < 0.5, "%s: %.1f dB (heard %.1f)", what,
       expected, heard);
}

static void checkSound(void)
{
  VEMLTEngine *plain = showing(VETestToneMP4(), NULL);
  PASS(levelIn(plain, 0.5, 1.0) > 0.1, "the tone is heard (%.3f)",
       levelIn(plain, 0.5, 1.0));

  VEMLTEngine *muted =
    showing(VETestToneMP4(), ^(VEClip *clip) { clip.muted = YES; });
  PASS(levelIn(muted, 0.0, 2.0) == 0.0, "a muted clip is digital silence");
  VEMLTEngine *mutedKeys = showing(VETestToneMP4(), ^(VEClip *clip) {
    clip.muted = YES;
    [clip.volumeKeyframes setValue: 1.0 atTime: 0.0];
  });
  PASS(levelIn(mutedKeys, 0.0, 2.0) == 0.0, "whatever its keys say");
  VEMLTEngine *zero =
    showing(VETestToneMP4(), ^(VEClip *clip) { clip.volume = 0.0; });
  PASS(levelIn(zero, 0.0, 2.0) == 0.0, "and so is a volume of nothing");

  checkSoundLevel("half the volume", -6.0, 0.5, 1.5,
                  ^(VEClip *clip) { clip.volume = 0.5; });
  checkSoundLevel("double the volume", 6.0, 0.5, 1.5,
                  ^(VEClip *clip) { clip.volume = 2.0; });
  checkSoundLevel("double the gain", 6.0, 0.5, 1.5,
                  ^(VEClip *clip) { clip.audioGain = 2.0; });
  checkSoundLevel("gain and volume against each other", 0.0, 0.5, 1.5,
                  ^(VEClip *clip) { clip.audioGain = 4.0; clip.volume = 0.25; });

  checkSoundLevel("half way through a fade in", -6.0, 0.48, 0.52,
                  ^(VEClip *clip) { clip.fadeInSeconds = 1.0; });
  checkSoundLevel("after a fade in", 0.0, 1.2, 1.8,
                  ^(VEClip *clip) { clip.fadeInSeconds = 1.0; });
  checkSoundLevel("half way through a fade out", -6.0, 1.48, 1.52,
                  ^(VEClip *clip) { clip.fadeOutSeconds = 1.0; });
  checkSoundLevel("before a fade out", 0.0, 0.2, 0.8,
                  ^(VEClip *clip) { clip.fadeOutSeconds = 1.0; });
  VEMLTEngine *fading = showing(VETestCornersMP4(), ^(VEClip *clip) {
    clip.fadeInSeconds = 1.0;
    clip.fadeOutSeconds = 1.0;
  });
  PASS_EQUAL(corners(fading, 0.0, 0.1), @"RGBY",
             "a fade of the sound leaves the picture alone");

  void (^keys)(VEClip *) = ^(VEClip *clip) {
    [clip.volumeKeyframes setValue: 1.0 atTime: 0.0];
    [clip.volumeKeyframes setValue: 0.0 atTime: 2.0];
  };
  checkSoundLevel("a volume key at half time", -6.0, 0.98, 1.02, keys);
  checkSoundLevel("and at a quarter", -2.5, 0.48, 0.52, keys);
  checkSoundLevel("a held key", 0.0, 1.0, 1.8, ^(VEClip *clip) {
    [clip.volumeKeyframes setValue: 1.0 atTime: 0.0];
    [clip.volumeKeyframes setValue: 0.0 atTime: 1.9];
    [clip.volumeKeyframes setStyleForAllKeys: VEKeyframeStyleHold];
  });
}

/* Music under a voice, on tracks that have a gain and a side. */
static void checkMusic(void)
{
  VEProject *project = film();
  VEClip *voice = clipOf(project, VETestRedMP4());
  voice.sourceIn = 0.0;
  voice.sourceOut = 1.0;
  VEClip *before = clipOf(project, VETestBlueMP4());
  before.sourceIn = 0.0;
  before.sourceOut = 2.0;
  VEClip *music = clipOf(project, VETestToneMP4());
  music.sourceIn = 0.5;
  music.sourceOut = 3.5;
  [project.timeline appendClipsToMain: @[ before, voice ]];
  VETrack *track = [project.timeline trackForKind: VETrackKindMusic];
  [track addClip: music];

  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  double plain = levelIn(engine, 2.4, 2.6);
  PASS(plain > 0.1, "music plays (%.3f)", plain);

  VEDuckingEffect *duck =
    [[[VEDuckingEffect alloc] initWithReduction: 0.75
                             transitionDuration: 0.2] autorelease];
  duck.enabled = YES;
  voice.duckingEffect = duck;
  [engine projectDidChange];
  double under = decibels(levelIn(engine, 2.4, 2.6), plain);
  PASS(fabs(under + 12.0) < 0.5,
       "under the voice it goes down to a quarter (%.1f dB)", under);
  double outside = decibels(levelIn(engine, 0.5, 1.5), plain);
  PASS(fabs(outside) < 0.5, "and nowhere else (%.1f dB)", outside);
  double going = decibels(levelIn(engine, 2.08, 2.12), plain);
  PASS(going < -2.0 && going > -7.0, "gradually (%.1f dB)", going);
  voice.duckingEffect = nil;

  track.gain = 0.5;
  [engine projectDidChange];
  double less = decibels(levelIn(engine, 0.5, 1.5), plain);
  PASS(fabs(less + 6.0) < 0.5, "half the track's gain is %.1f dB", less);
  track.gain = 1.0;

  music.fadeInSeconds = 1.0;
  [engine projectDidChange];
  double fading = decibels(levelIn(engine, 0.48, 0.52), plain);
  PASS(fabs(fading + 6.0) < 0.5, "music fades in too (%.1f dB)", fading);
  music.fadeInSeconds = 0.0;

  track.pan = -1.0;
  [engine projectDidChange];
  VETestSound left = VETestEngineSound(engine, 0.5, 0.5, 0);
  VETestSound right = VETestEngineSound(engine, 0.5, 0.5, 1);
  PASS(VETestLevel(left) > 0.1 && VETestLevel(right) < 0.01,
       "a track on the left is heard on the left (%.3f, %.3f)",
       VETestLevel(left), VETestLevel(right));
  VETestFreeSound(left);
  VETestFreeSound(right);
  track.pan = 1.0;
  [engine projectDidChange];
  left = VETestEngineSound(engine, 0.5, 0.5, 0);
  right = VETestEngineSound(engine, 0.5, 0.5, 1);
  PASS(VETestLevel(right) > 0.1 && VETestLevel(left) < 0.01,
       "and one on the right on the right (%.3f, %.3f)",
       VETestLevel(left), VETestLevel(right));
  VETestFreeSound(left);
  VETestFreeSound(right);
}

static NSString *turned(double degrees, double inset)
{
  return corners(showing(VETestCornersMP4(), ^(VEClip *clip) {
    clip.rotationDegrees = degrees;
  }), 1.0, inset);
}

static void checkPlacement(void)
{
  PASS_EQUAL(corners(showing(VETestCornersMP4(), NULL), 1.0, 0.1), @"RGBY",
             "the picture as it is");
  PASS_EQUAL(corners(showing(VETestCornersMP4(), ^(VEClip *clip) {
    clip.flipHorizontal = YES; }), 1.0, 0.1), @"GRYB",
             "flipped across, left is right");
  PASS_EQUAL(corners(showing(VETestCornersMP4(), ^(VEClip *clip) {
    clip.flipVertical = YES; }), 1.0, 0.1), @"BYRG",
             "flipped down, up is down");
  PASS_EQUAL(corners(showing(VETestCornersMP4(), ^(VEClip *clip) {
    clip.flipHorizontal = YES;
    clip.flipVertical = YES; }), 1.0, 0.1), @"YBGR", "and both");
  PASS_EQUAL(turned(180.0, 0.1), @"YBGR", "turned by half");

  /* A 16:9 picture on its side is 0.32 of the frame wide. */
  PASS_EQUAL(turned(90.0, 0.4), @"BRYG", "turned to the right");
  PASS_EQUAL(turned(270.0, 0.4), @"GYRB", "turned to the left");
  NSData *side = VETestEnginePicture(showing(VETestCornersMP4(),
    ^(VEClip *clip) { clip.rotationDegrees = 90.0; }), 1.0, W, H);
  NSString *column = [NSString stringWithFormat: @"%c%c%c%c%c",
    colourAt(side, 0.45, 0.03), colourAt(side, 0.45, 0.97),
    colourAt(side, 0.30, 0.5), colourAt(side, 0.70, 0.5),
    colourAt(side, 0.37, 0.25)];
  PASS_EQUAL(column, @"BY..B", "it reaches from top to bottom, with "
             "nothing at its sides and nothing cut off");

  /* Keys: at the middle of the clip half of the way has been gone. */
  NSString *moved = corners(showing(VETestCornersMP4(), ^(VEClip *clip) {
    [clip.positionXKeyframes setValue: 0.0 atTime: 0.0];
    [clip.positionXKeyframes setValue: 320.0 atTime: 2.0]; }), 1.0, 0.1);
  PASS_EQUAL(moved, @".R.B", "half way out of the frame to the right");
  moved = corners(showing(VETestCornersMP4(), ^(VEClip *clip) {
    [clip.positionYKeyframes setValue: 0.0 atTime: 0.0];
    [clip.positionYKeyframes setValue: 180.0 atTime: 2.0]; }), 1.0, 0.1);
  PASS_EQUAL(moved, @"..RG", "and downwards");
  moved = corners(showing(VETestCornersMP4(), ^(VEClip *clip) {
    [clip.positionXKeyframes setValue: 0.0 atTime: 0.0];
    [clip.positionXKeyframes setValue: 320.0 atTime: 2.0];
    [clip.positionXKeyframes setStyleForAllKeys: VEKeyframeStyleHold]; }),
    1.6, 0.1);
  PASS_EQUAL(moved, @"RGBY", "a held key does not move until the next");

  void (^shrinking)(VEClip *) = ^(VEClip *clip) {
    [clip.scaleKeyframes setValue: 1.0 atTime: 0.0];
    [clip.scaleKeyframes setValue: 0.0 atTime: 2.0];
  };
  PASS_EQUAL(corners(showing(VETestCornersMP4(), shrinking), 1.0, 0.22),
             @"....", "at half the size the edges are free");
  PASS_EQUAL(corners(showing(VETestCornersMP4(), shrinking), 1.0, 0.3),
             @"RGBY", "and the picture is in the middle");
  NSData *large = VETestEnginePicture(showing(VETestToneMP4(),
    ^(VEClip *clip) { [clip.scaleKeyframes setValue: 2.0 atTime: 0.0]; }),
    1.0, W, H);
  NSData *plain =
    VETestEnginePicture(showing(VETestToneMP4(), NULL), 1.0, W, H);
  PASS(VETestPictureDifference(large, plain) > 10.0,
       "at twice the size it is another picture (%.1f)",
       VETestPictureDifference(large, plain));

  NSString *turning = corners(showing(VETestCornersMP4(), ^(VEClip *clip) {
    [clip.rotationKeyframes setValue: 0.0 atTime: 0.0];
    [clip.rotationKeyframes setValue: 360.0 atTime: 2.0]; }), 1.0, 0.1);
  PASS_EQUAL(turning, @"YBGR", "half way through a full turn");

  /* A turned picture that is also flipped and moved. */
  NSString *all = corners(showing(VETestCornersMP4(), ^(VEClip *clip) {
    clip.flipHorizontal = YES;
    clip.rotationDegrees = 180.0;
    [clip.positionXKeyframes setValue: 160.0 atTime: 0.0]; }), 1.0, 0.1);
  PASS_EQUAL(all, @".B.R", "flipped, turned and moved at once");
}

static void checkTransparency(void)
{
  double full = brightness(showing(VETestCornersMP4(), NULL), 1.0);
  double half = brightness(showing(VETestCornersMP4(), ^(VEClip *clip) {
    clip.opacity = 0.5; }), 1.0);
  PASS(fabs(half / full - 0.5) < 0.03, "half the opacity over black is half "
       "as bright (%.2f)", half / full);
  double in = brightness(showing(VETestCornersMP4(), ^(VEClip *clip) {
    clip.opacityFadeInDuration = 1.0; }), 0.48);
  PASS(fabs(in / full - 0.5) < 0.04, "half way from black (%.2f)", in / full);
  double out = brightness(showing(VETestCornersMP4(), ^(VEClip *clip) {
    clip.opacityFadeOutDuration = 1.0; }), 1.48);
  PASS(fabs(out / full - 0.5) < 0.04, "half way to black (%.2f)", out / full);
  double key = brightness(showing(VETestCornersMP4(), ^(VEClip *clip) {
    [clip.opacityKeyframes setValue: 0.0 atTime: 0.0];
    [clip.opacityKeyframes setValue: 1.0 atTime: 2.0]; }), 0.6);
  PASS(fabs(key / full - 0.3) < 0.04, "opacity keys (%.2f)", key / full);
}

static void checkMotionPresets(void)
{
  VEMLTEngine *plain = showing(VETestToneMP4(), NULL);
  for (int preset = VEAutoMotionPresetSlowZoomIn;
       preset <= VEAutoMotionPresetPanAndZoom; preset++)
    {
      VEMLTEngine *moving = showing(VETestToneMP4(), ^(VEClip *clip) {
        clip.autoMotionPreset = preset; });
      double early = VETestPictureDifference(
        VETestEnginePicture(moving, 0.0, W, H),
        VETestEnginePicture(plain, 0.0, W, H));
      double late = VETestPictureDifference(
        VETestEnginePicture(moving, 1.96, W, H),
        VETestEnginePicture(plain, 1.96, W, H));
      BOOL right = preset == VEAutoMotionPresetSlowZoomIn
        ? early < 1.0 && late > 5.0
        : preset == VEAutoMotionPresetSlowZoomOut
          ? early > 5.0 && late < 1.0 : early > 5.0 && late > 5.0;
      PASS(right, "%s moves (%.1f, then %.1f)",
           VEAutoMotionPresetGetTitle(preset).UTF8String, early, late);
      NSString *edges = corners(showing(VETestCornersMP4(), ^(VEClip *clip) {
        clip.autoMotionPreset = preset; }), 1.96, 0.01);
      PASS_EQUAL(edges, @"RGBY", "without an edge in the frame");
    }
  /* Where the crossing of the four colours is says where it went. */
  VEMLTEngine *left = showing(VETestCornersMP4(), ^(VEClip *clip) {
    clip.autoMotionPreset = VEAutoMotionPresetPanLeft; });
  NSData *first = VETestEnginePicture(left, 0.0, W, H);
  NSData *last = VETestEnginePicture(left, 1.96, W, H);
  PASS(colourAt(first, 0.55, 0.2) == 'R' && colourAt(last, 0.45, 0.2) == 'G',
       "a pan to the left moves the picture to the left");
}

static void checkStorylineAndSource(void)
{
  /* The settings of a clip also hold while it dissolves into the next. */
  VEProject *project = film();
  VEClip *first = clipOf(project, VETestCornersMP4());
  VEClip *second = clipOf(project, VETestCornersMP4());
  first.flipHorizontal = YES;
  second.flipHorizontal = YES;
  first.volume = 0.5;
  second.volume = 0.5;
  VETransitionModel *dissolve =
    [VETransitionModel transitionWithID: VETransitionDissolve
                        durationSeconds: 1.0];
  first.transitionOut = dissolve;
  [dissolve release];
  [project.timeline appendClipsToMain: @[ first, second ]];
  [project.timeline packMainTrack];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  PASS_EQUAL(corners(engine, 1.5, 0.1), @"GRYB",
             "a flipped clip stays flipped while it dissolves");
  PASS(levelIn(engine, 1.4, 1.6) < 0.12, "and keeps its volume (%.3f)",
       levelIn(engine, 1.4, 1.6));

  VEMLTEngine *plain = showing(VETestRampMP4(), NULL);
  VEMLTEngine *backwards = showing(VETestRampMP4(), ^(VEClip *clip) {
    clip.reversed = YES; });
  PASS(fabs(brightness(backwards, 0.2) - brightness(plain, 1.8)) < 8.0
       && brightness(backwards, 0.2) > brightness(backwards, 1.8) + 30.0,
       "a reversed clip runs from its end to its start");
  VEMLTEngine *fast = showing(VETestRampMP4(), ^(VEClip *clip) {
    clip.speed = 2.0; });
  PASS(fabs(brightness(fast, 0.5) - brightness(plain, 1.0)) < 8.0
       && fabs([fast duration] - 1.0) < 0.05,
       "one at 2x is at its middle after a quarter of the time");
  VEMLTEngine *still = showing(VETestRampMP4(), ^(VEClip *clip) {
    clip.frozen = YES; });
  PASS(fabs(brightness(still, 0.1) - brightness(still, 1.9)) < 2.0,
       "a frozen one stands still");
}

/* Grey 0.5 over red, green, blue and yellow, in each way there is. */
static void checkBlending(void)
{
  struct { VEBlendMode mode; const char *name; double red, green; } modes[] = {
    /* What the red corner becomes, which is (0.91, 0, 0) once it has been
     * through the video encoder. */
    { VEBlendModeNormal, "normal", 0.5, 0.5 },
    { VEBlendModeMultiply, "multiply", 0.46, 0.0 },
    { VEBlendModeScreen, "screen", 1.0, 0.5 },
    { VEBlendModeOverlay, "overlay", 0.91, 0.0 },
    { VEBlendModeHardLight, "hard light", 0.91, 0.0 },
    { VEBlendModeSoftLight, "soft light", 0.91, 0.0 },
    { VEBlendModeDifference, "difference", 0.41, 0.5 },
    { VEBlendModeExclusion, "exclusion", 0.5, 0.5 }
  };
  for (int i = 0; i < 8; i++)
    {
      VEProject *project = film();
      [project.timeline appendClipsToMain:
        @[ clipOf(project, VETestCornersMP4()) ]];
      VEClip *grey = [[VEClip titleClipWithText: @"" durationSeconds: 2.0]
                       autorelease];
      grey.titlePayload = @{ VETitleTextKey: @"",
                             VETitleBackgroundColorHexKey: @"#808080",
                             VETitleBackgroundAlphaKey: @1.0 };
      /* Behind one that blends as usual, on the same track. */
      VEClip *other = [[grey copy] autorelease];
      other.uniqueID = @"other";
      other.sourceOut = 0.5;
      grey.timelineStart = 0.5;
      grey.sourceOut = 1.5;
      grey.blendMode = modes[i].mode;
      VETrack *track = [project.timeline trackForKind: VETrackKindOverlay];
      [track addClip: other];
      [track addClip: grey];
      VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
      [engine synchronizeWithProject: project error: NULL];
      const unsigned char *p =
        [VETestEnginePicture(engine, 1.0, W, H) bytes];
      p += (10 * W + 10) * 3;
      PASS(fabs(p[0] / 255.0 - modes[i].red) < 0.06
           && fabs(p[1] / 255.0 - modes[i].green) < 0.06,
           "%s: %.2f %.2f (got %.2f %.2f)", modes[i].name, modes[i].red,
           modes[i].green, p[0] / 255.0, p[1] / 255.0);
      p = [VETestEnginePicture(engine, 0.2, W, H) bytes];
      p += (10 * W + 10) * 3;
      PASS(abs(p[0] - 128) < 10 && abs(p[1] - 128) < 10,
           "and the clip beside it is not touched");
    }

  /* Clips of one track at the same time: both are there. */
  VEProject *project = film();
  VETrack *track = [project.timeline trackForKind: VETrackKindOverlay];
  for (int i = 0; i < 2; i++)
    {
      VEClip *clip = clipOf(project, VETestCornersMP4());
      clip.timelineStart = i * 0.5;
      [clip.scaleKeyframes setValue: 0.5 atTime: 0.0];
      [clip.positionXKeyframes setValue: i ? 80.0 : -80.0 atTime: 0.0];
      [track addClip: clip];
    }
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  NSData *both = VETestEnginePicture(engine, 1.0, W, H);
  PASS(colourAt(both, 0.1, 0.4) == 'R' && colourAt(both, 0.6, 0.4) == 'R',
       "two clips that overlap on one track are both shown");
}

/* How much neighbouring pixels differ, which is what sharpness is. */
static double detail(VEMLTEngine *engine)
{
  NSData *picture = VETestEnginePicture(engine, 1.0, W, H);
  const unsigned char *p = [picture bytes];
  double sum = 0.0;
  for (NSUInteger i = 3; i < [picture length]; i++)
    sum += abs(p[i] - p[i - 3]);
  return [picture length] > 0 ? sum / [picture length] : -1.0;
}

static VEMLTEngine *withPreset(NSString *presetID)
{
  return showing(VETestToneMP4(), ^(VEClip *clip) {
    [clip.effects addObjectsFromArray:
      [VEEffectCatalog effectsFromPresetID: presetID]];
  });
}

static void checkSharpen(void)
{
  double plain = detail(showing(VETestToneMP4(), NULL));
  double subtle = detail(withPreset(@"subtle-sharpen"));
  double strong = detail(withPreset(@"strong-sharpen"));
  PASS(subtle > plain * 1.02 && strong > subtle * 1.05,
       "sharpening shows more detail, the strong one more than the subtle "
       "one (%.2f, %.2f, %.2f)", plain, subtle, strong);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  checkSound();
  checkMusic();
  checkPlacement();
  checkTransparency();
  checkMotionPresets();
  checkStorylineAndSource();
  checkBlending();
  checkSharpen();
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
