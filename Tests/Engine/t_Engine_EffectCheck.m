/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Everything that can be added to a clip does what its name says, and
 * every one of its numbers changes something: effects and their presets,
 * sound effects, transitions, stabilization, titles and their styles. What
 * the settings of a clip do is measured in t_Engine_RenderCheck.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEAudioEffect.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEEffect.h"
#import "../../Model/VEEffectCatalog.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETitleTemplate.h"
#import "../../Model/VETrack.h"
#import "../../Model/VETransitionModel.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

enum { W = 160, H = 90 };

typedef struct { double r, g, b; } Colour;

static VEProject *film(void)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 320;
  project.settings.height = 180;
  return project;
}

static VEClip *clipOf(VEProject *project, NSString *path, double from,
                      double to)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.durationSeconds = to;
  asset.hasAudio = YES;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = from;
  clip.sourceOut = to;
  return clip;
}

static VEMLTEngine *engineOf(VEProject *project)
{
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  if (![engine synchronizeWithProject: project error: NULL])
    fprintf(stderr, "not built: %s\n",
            engine.graphError.localizedDescription.UTF8String);
  return engine;
}

static NSData *pictureOf(NSString *path, NSArray<VEEffect *> *effects)
{
  VEProject *project = film();
  VEClip *clip = clipOf(project, path, 1.0, 2.0);
  [clip.effects addObjectsFromArray: effects];
  [project.timeline appendClipsToMain: @[ clip ]];
  return VETestEnginePicture(engineOf(project), 0.4, W, H);
}

static VEEffect *effect(NSString *effectID, NSDictionary *values)
{
  VEEffect *made = [VEEffectCatalog freshEffectWithID: effectID];
  for (NSString *name in values)
    [made setNumber: [values[name] doubleValue] forParameterNamed: name];
  return made;
}

/* The viewer asks for a small picture, the export for the whole frame. The
 * squares had as many pixels in both, so they were larger in the viewer
 * than in the film. */
static void testMosaicInFilm(void)
{
  struct { const char *what; int media, w, h; double scale; BOOL flip, proxy; }
    films[] = {
      { "as large as the film", 640, 640, 360, 1.0, NO },
      { "larger than the film", 1280, 640, 360, 1.0, NO },
      { "in an upright film", 1280, 360, 640, 1.0, NO },
      { "smaller than the film", 320, 640, 360, 1.0, NO },
      { "enlarged", 640, 640, 360, 1.5, NO },
      { "flipped", 1280, 640, 360, 1.0, YES },
      { "with a proxy", 1280, 640, 360, 1.0, NO, YES },
      { "flipped, with a proxy", 1280, 640, 360, 1.0, YES, YES } };
  for (int i = 0; i < 8; i++)
    {
      int w = films[i].w, h = films[i].h;
      VEProject *project = film();
      project.settings.width = w;
      project.settings.height = h;
      VEClip *clip = clipOf(project, VETestRampsMP4(films[i].media,
                                       films[i].media * 9 / 16), 1.0, 2.0);
      clip.flipHorizontal = films[i].flip;
      [clip.scaleKeyframes setValue: films[i].scale atTime: 0.0];
      /* A place and squares that are on no pixel. */
      [clip.effects addObject:
        effect(@"mosaic", @{ @"center-x": @0.503, @"center-y": @0.501,
                             @"width": @0.571, @"height": @0.905,
                             @"block": @8.7 })];
      [project.timeline appendClipsToMain: @[ clip ]];
      NSString *path = VETestExport(project, @"mosaic.mp4", nil, NULL);
      if (films[i].proxy)
        {
          VEMediaAsset *asset = [project assetWithID: clip.assetID];
          asset.width = films[i].media;
          asset.height = films[i].media * 9 / 16;
          asset.proxyURL = [NSURL fileURLWithPath: VETestRampsMP4(320, 180)];
        }
      VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
      engine.useProxies = films[i].proxy;
      [engine synchronizeWithProject: project error: NULL];
      for (int part = 1; part <= 2; part++)
        {
          NSData *exported = VETestFilePicture(path, 0.4, w / part, h / part);
          NSData *shown = VETestEnginePicture(engine, 0.4, w / part, h / part);
          double difference = VETestPictureDifference(shown, exported);
          PASS(difference < 3.0, "the mosaic of a clip %s at 1/%d is that of "
               "the film (%.1f)", films[i].what, part, difference);
        }
    }
}

/* Mean colour of a part of the picture, 0 to 1. */
static Colour colourIn(NSData *picture, double x0, double y0, double x1,
                       double y1)
{
  Colour c = { 0, 0, 0 };
  const unsigned char *p = [picture bytes];
  int n = 0;
  if ([picture length] != W * H * 3)
    return (Colour){ -1, -1, -1 };
  for (int y = (int)(y0 * H); y < (int)(y1 * H); y++)
    for (int x = (int)(x0 * W); x < (int)(x1 * W); x++, n++)
      {
        const unsigned char *q = p + (y * W + x) * 3;
        c.r += q[0] / 255.0;
        c.g += q[1] / 255.0;
        c.b += q[2] / 255.0;
      }
  return (Colour){ c.r / n, c.g / n, c.b / n };
}

static double light(Colour c)
{
  return (c.r + c.g + c.b) / 3.0;
}


/* A grey that is neither dark nor bright, the red corner and so on. */
static Colour cornerWith(NSString *effectID, NSDictionary *values)
{
  return colourIn(pictureOf(VETestCornersMP4(),
                            @[ effect(effectID, values) ]),
                  0.1, 0.1, 0.2, 0.2);
}

static Colour greyWith(NSString *effectID, NSDictionary *values)
{
  return colourIn(pictureOf(VETestGreyMP4(), @[ effect(effectID, values) ]),
                  0.3, 0.3, 0.7, 0.7);
}

static BOOL is(double value, double expected, double tolerance)
{
  return fabs(value - expected) <= tolerance;
}

static void checkEffects(void)
{
  Colour grey = colourIn(pictureOf(VETestGreyMP4(), @[]), 0.3, 0.3, 0.7, 0.7);
  PASS(is(light(grey), 0.4, 0.02), "the grey is grey (%.2f)", light(grey));

  Colour c = greyWith(@"brightness", @{ @"level": @1.5 });
  PASS(is(light(c), 0.6, 0.06), "brightness 1.5 is half as bright again "
       "(%.2f)", light(c));
  Colour dark = greyWith(@"contrast", @{ @"level": @1.5 });
  Colour flat = greyWith(@"contrast", @{ @"level": @0.0 });
  PASS(light(dark) < light(grey) - 0.02 && is(light(flat), 0.5, 0.03),
       "contrast moves away from the middle and back to it (%.2f, %.2f)",
       light(dark), light(flat));
  c = cornerWith(@"saturation", @{ @"level": @0.0 });
  PASS(is(c.r, c.g, 0.03) && is(c.g, c.b, 0.03) && c.r > 0.1,
       "without saturation red is grey (%.2f %.2f %.2f)", c.r, c.g, c.b);
  c = greyWith(@"exposure", @{ @"stops": @1.0 });
  PASS(is(light(c), 0.8, 0.06), "a stop more is twice as bright (%.2f)",
       light(c));
  c = greyWith(@"exposure", @{ @"stops": @(-1.0) });
  PASS(is(light(c), 0.2, 0.04), "and one less half (%.2f)", light(c));
  c = greyWith(@"temperature", @{ @"kelvin": @3000.0 });
  PASS(c.r > c.b + 0.1, "3000 K is warm (%.2f %.2f %.2f)", c.r, c.g, c.b);
  c = greyWith(@"temperature", @{ @"kelvin": @11000.0 });
  PASS(c.b > c.r + 0.03, "11000 K is cold (%.2f %.2f %.2f)", c.r, c.g, c.b);
  c = greyWith(@"grade", @{ @"gain-r": @0.0 });
  PASS(c.r < 0.05 && is(c.g, 0.4, 0.04), "a grade without red gain has no red "
       "(%.2f %.2f %.2f)", c.r, c.g, c.b);
  c = greyWith(@"grade", @{ @"gamma-g": @2.0, @"lift-b": @0.3 });
  PASS(c.g > c.r + 0.1 && c.b > c.r + 0.1,
       "gamma and lift raise theirs (%.2f %.2f %.2f)", c.r, c.g, c.b);
  c = greyWith(@"opacity", @{ @"opacity": @0.5 });
  PASS(is(light(c), 0.2, 0.03), "half the opacity over black (%.2f)", light(c));

  /* Looks: what they do to red and to grey, all of it and half. */
  c = cornerWith(@"black-white", @{});
  PASS(is(c.r, c.g, 0.02) && is(c.g, c.b, 0.02) && is(c.r, 0.21, 0.06),
       "red in black and white is a dark grey (%.2f %.2f %.2f)",
       c.r, c.g, c.b);
  c = cornerWith(@"black-white", @{ @"amount": @0.5 });
  PASS(is(c.r, 0.6, 0.06) && is(c.g, 0.1, 0.05),
       "half of it is half as red (%.2f %.2f %.2f)", c.r, c.g, c.b);
  c = greyWith(@"sepia", @{});
  PASS(c.r > c.g + 0.02 && c.g > c.b + 0.05, "sepia is brown "
       "(%.2f %.2f %.2f)", c.r, c.g, c.b);
  c = greyWith(@"warm", @{});
  PASS(c.r > 0.41 && c.b < 0.35, "warm has more red than blue (%.2f %.2f "
       "%.2f)", c.r, c.g, c.b);
  c = greyWith(@"cool", @{});
  PASS(c.b > 0.41 && c.r < 0.37, "cool the other way round (%.2f %.2f %.2f)",
       c.r, c.g, c.b);
  c = greyWith(@"vintage", @{});
  PASS(c.r > c.b + 0.03, "vintage is yellowish (%.2f %.2f %.2f)",
       c.r, c.g, c.b);
  Colour full = cornerWith(@"saturation", @{ @"level": @1.0 });
  c = cornerWith(@"faded", @{});
  PASS(c.g > full.g + 0.1 && c.r < full.r, "faded colors are pale "
       "(%.2f %.2f %.2f)", c.r, c.g, c.b);
  for (NSString *look in @[ @"black-white", @"sepia", @"warm", @"cool",
                            @"faded", @"vintage", @"dramatic", @"vivid" ])
    {
      c = greyWith(look, @{ @"amount": @0.0 });
      PASS(is(c.r, grey.r, 0.02) && is(c.g, grey.g, 0.02)
           && is(c.b, grey.b, 0.02), "none of %s changes nothing",
           look.UTF8String);
    }

  NSData *picture = pictureOf(VETestCornersMP4(),
                              @[ effect(@"crop", @{ @"left": @25.0,
                                                    @"top": @10.0 }) ]);
  PASS(light(colourIn(picture, 0.02, 0.3, 0.22, 0.4)) < 0.02
       && light(colourIn(picture, 0.3, 0.0, 0.4, 0.08)) < 0.02
       && colourIn(picture, 0.28, 0.15, 0.4, 0.4).r > 0.9
       && colourIn(picture, 0.9, 0.9, 1.0, 1.0).r > 0.9,
       "a crop takes its part of the left and the top, no more");
  picture = pictureOf(VETestCornersMP4(),
    @[ effect(@"resize", @{ @"width": @160.0, @"height": @90.0 }) ]);
  PASS(light(colourIn(picture, 0.0, 0.0, 0.22, 1.0)) < 0.02
       && colourIn(picture, 0.28, 0.3, 0.45, 0.45).r > 0.9,
       "resized to half it stands in the middle");
  /* Also when the media has another shape than the film. */
  NSString *shapes[] = { VETestShapeMP4(160, 120), VETestShapeMP4(120, 180),
                         VETestShapeMP4(640, 160) };
  for (int i = 0; i < 3; i++)
    {
      picture = pictureOf(shapes[i],
        @[ effect(@"resize", @{ @"width": @160.0, @"height": @90.0 }) ]);
      Colour left = colourIn(picture, 0.0, 0.0, 0.24, 1.0);
      Colour right = colourIn(picture, 0.76, 0.0, 1.0, 1.0);
      Colour above = colourIn(picture, 0.0, 0.0, 1.0, 0.24);
      Colour below = colourIn(picture, 0.0, 0.76, 1.0, 1.0);
      Colour middle = colourIn(picture, 0.45, 0.45, 0.55, 0.55);
      double most = 0.0;
      Colour around[] = { left, right, above, below };
      for (int j = 0; j < 4; j++)
        most = MAX(most, light(around[j]));
      PASS(most < 0.02 && light(middle) > 0.9,
           "resized to half, shape %d stands in the middle (%.2f %.2f %.2f "
           "%.2f, %.2f)", i, light(left), light(right), light(above),
           light(below), light(middle));
    }
  picture = pictureOf(VETestGreyMP4(),
    @[ effect(@"mask", @{ @"ellipse": @0.0, @"center-x": @0.25,
                          @"center-y": @0.5, @"width": @0.4,
                          @"height": @0.6, @"softness": @0.0 }) ]);
  PASS(is(light(colourIn(picture, 0.1, 0.25, 0.4, 0.75)), 0.4, 0.03)
       && light(colourIn(picture, 0.5, 0.0, 1.0, 1.0)) < 0.02
       && light(colourIn(picture, 0.0, 0.0, 1.0, 0.15)) < 0.02,
       "a mask shows its shape where it was put");
  /* The place is one of the picture, also when the frame has bars. */
  double sharp = 0.0, hidden = 0.0;
  for (int i = 0; i < 2; i++)
    {
      picture = pictureOf(VETestCornersMP4(), i == 0 ? @[] : @[
        effect(@"mosaic", @{ @"center-x": @0.5, @"center-y": @0.2,
                             @"width": @0.2, @"height": @0.2,
                             @"block": @15.0 }) ]);
      *(i ? &hidden : &sharp) = colourIn(picture, 0.487, 0.15, 0.497, 0.25).r;
    }
  PASS(sharp > 0.9 && hidden < 0.7, "a mosaic hides what is there (%.2f, "
       "%.2f)", sharp, hidden);
  PASS(is(colourIn(picture, 0.487, 0.4, 0.497, 0.45).r, sharp, 0.1),
       "and nothing else");
  testMosaicInFilm();
  double plain = 0.0, soft = 0.0;
  for (int i = 0; i < 2; i++)
    {
      picture = pictureOf(VETestCornersMP4(),
        @[ effect(@"blur", @{ @"radius": i ? @20.0 : @0.0 }) ]);
      /* How red the green side is just beside the edge between them. */
      *(i ? &soft : &plain) = colourIn(picture, 0.51, 0.1, 0.53, 0.3).r;
    }
  PASS(plain < 0.1 && soft > 0.2, "a blur runs over an edge (%.2f, %.2f)",
       plain, soft);

  /* A table that turns every colour into its opposite. */
  NSString *table =
    [VETestFixtureDir() stringByAppendingPathComponent: @"negative.cube"];
  [@"LUT_3D_SIZE 2\n1 1 1\n0 1 1\n1 0 1\n0 0 1\n1 1 0\n0 1 0\n1 0 0\n0 0 0\n"
    writeToFile: table atomically: YES encoding: NSUTF8StringEncoding
          error: NULL];
  VEEffect *lut = effect(@"lut", @{});
  lut.filePath = table;
  c = colourIn(pictureOf(VETestCornersMP4(), @[ lut ]), 0.1, 0.1, 0.2, 0.2);
  PASS(c.r < 0.1 && c.g > 0.9 && c.b > 0.9,
       "a lookup table is used (%.2f %.2f %.2f)", c.r, c.g, c.b);
}

/* Each number of each effect on its own, from one end to the other. */
static void checkEveryNumber(void)
{
  PASS([VEEffectCatalog addPluginsFromDirectory:
         @"../../Resources/PluginExamples"] == 1, "the example plugin is read");
  for (VEEffectDefinition *definition in [VEEffectCatalog allEffects])
    for (VEEffectParameterSpec *spec in definition.parameters)
      /* Clicks need a recording, t_Engine_ClickRings has one. */
      if (![definition.effectID isEqualToString: @"clicks"])
      {
        NSMutableDictionary *low = [NSMutableDictionary dictionary];
        /* The other side of a frame limits a picture that keeps its shape. */
        if ([definition.effectID isEqualToString: @"resize"])
          for (VEEffectParameterSpec *other in definition.parameters)
            low[other.name] = @320.0;
        /* The picture is black at the sides, where nothing can be hidden. */
        if ([definition.effectID isEqualToString: @"mosaic"])
          low[@"width"] = low[@"height"] = @0.8;
        NSMutableDictionary *high = [[low mutableCopy] autorelease];
        low[spec.name] = @(spec.minimumValue);
        high[spec.name] = @(spec.maximumValue);
        double difference = VETestPictureDifference(
          pictureOf(VETestToneMP4(), @[ effect(definition.effectID, low) ]),
          pictureOf(VETestToneMP4(), @[ effect(definition.effectID, high) ]));
        PASS(difference > 1.5, "%s: %s changes the picture (%.1f)",
             definition.effectID.UTF8String, spec.name.UTF8String, difference);
      }
  NSData *plain = pictureOf(VETestToneMP4(), @[]);
  for (VEEffectPreset *preset in [VEEffectCatalog allPresets])
    {
      double difference = VETestPictureDifference(plain,
        pictureOf(VETestToneMP4(),
                  [VEEffectCatalog effectsFromPresetID: preset.presetID]));
      PASS(difference > 0.5, "the preset %s changes the picture (%.1f)",
           preset.presetID.UTF8String, difference);
    }
}

#pragma mark - Sound

static VETestSound soundWith(NSString *path, double seconds,
                             VEAudioEffectType type, NSDictionary *params,
                             double volume)
{
  VEProject *project = film();
  VEClip *clip = clipOf(project, path, 0.0, seconds);
  clip.audioGain = volume;   // before the effects
  if (params != nil)
    [clip.audioEffects addObject:
      [[VEAudioEffect audioEffectWithType: type params: params] autorelease]];
  [project.timeline appendClipsToMain: @[ clip ]];
  return VETestEngineSound(engineOf(project), 0.0, seconds, 0);
}

static double levelWith(NSString *path, double seconds, double from, double to,
                        VEAudioEffectType type, NSDictionary *params,
                        double volume)
{
  VETestSound sound = soundWith(path, seconds, type, params, volume);
  VETestSound part = VETestPartOfSound(sound, from, to - from);
  double level = VETestLevel(part);
  VETestFreeSound(part);
  VETestFreeSound(sound);
  return 20.0 * log10(MAX(level, 1e-9));
}

static void checkSoundEffects(void)
{
  NSString *tone = VETestToneMP4();
  double plain = levelWith(tone, 3.0, 1.0, 2.0, 0, nil, 1.0);
  double less = levelWith(tone, 3.0, 1.0, 2.0, VEAudioEffectTypeEQ,
                          @{ @"gain": @(-12.0) }, 1.0);
  PASS(is(less - plain, -12.0, 0.5), "EQ -12 is 12 dB less (%.1f)",
       less - plain);

  /* The tone peaks at -12 dB: 18 dB over a threshold of -30, of which a
   * ratio of 2 leaves 9 and one of 6 leaves 3. */
  NSDictionary *(^compressor)(double, double, double, double) =
    ^(double threshold, double ratio, double attack, double release) {
      return @{ @"threshold": @(threshold), @"ratio": @(ratio),
                @"attack": @(attack), @"release": @(release) }; };
  double two = levelWith(tone, 3.0, 1.0, 2.0, VEAudioEffectTypeCompressor,
                         compressor(-30.0, 2.0, 10.0, 100.0), 1.0);
  double six = levelWith(tone, 3.0, 1.0, 2.0, VEAudioEffectTypeCompressor,
                         compressor(-30.0, 6.0, 10.0, 100.0), 1.0);
  double quiet = levelWith(tone, 3.0, 1.0, 2.0, VEAudioEffectTypeCompressor,
                           compressor(-6.0, 6.0, 10.0, 100.0), 1.0);
  PASS(is(two - plain, -9.0, 3.0) && is(six - plain, -15.0, 4.0)
       && is(quiet - plain, 0.0, 1.0),
       "the compressor holds back what is over its threshold by its ratio "
       "(%.1f, %.1f, %.1f)", two - plain, six - plain, quiet - plain);
  double slow = levelWith(tone, 3.0, 0.1, 0.3, VEAudioEffectTypeCompressor,
                          compressor(-30.0, 6.0, 900.0, 1000.0), 1.0);
  double fast = levelWith(tone, 3.0, 0.1, 0.3, VEAudioEffectTypeCompressor,
                          compressor(-30.0, 6.0, 1.0, 1000.0), 1.0);
  PASS(slow > fast + 3.0, "a slow attack lets the start through (%.1f, %.1f)",
       slow - plain, fast - plain);
  /* Loud for a second, then quiet: how soon the quiet part recovers. */
  double held = levelWith(VETestLoudQuietWAV(), 3.0, 1.1, 1.3,
                          VEAudioEffectTypeCompressor,
                          compressor(-30.0, 6.0, 1.0, 2000.0), 1.0);
  double freed = levelWith(VETestLoudQuietWAV(), 3.0, 1.1, 1.3,
                           VEAudioEffectTypeCompressor,
                           compressor(-30.0, 6.0, 1.0, 10.0), 1.0);
  PASS(freed > held + 3.0, "a slow release holds the quiet part down "
       "(%.1f, %.1f)", held, freed);

  /* A burst and then silence, where only the room is heard. */
  NSDictionary *(^room)(double, double, double) =
    ^(double size, double damping, double wet) {
      return @{ @"roomSize": @(size), @"damping": @(damping),
                @"wetDry": @(wet) }; };
  NSString *burst = VETestBurstWAV();
  double dry = levelWith(burst, 3.0, 0.8, 1.2, 0, nil, 1.0);
  double tail = levelWith(burst, 3.0, 0.8, 1.2, VEAudioEffectTypeReverb,
                          room(0.5, 0.5, 0.5), 1.0);
  double wet = levelWith(burst, 3.0, 0.8, 1.2, VEAudioEffectTypeReverb,
                         room(0.5, 0.5, 1.0), 1.0);
  double large = levelWith(burst, 3.0, 0.8, 1.2, VEAudioEffectTypeReverb,
                           room(1.0, 0.5, 0.5), 1.0);
  double damped = levelWith(burst, 3.0, 0.8, 1.2, VEAudioEffectTypeReverb,
                            room(0.5, 1.0, 0.5), 1.0);
  double bright = levelWith(burst, 3.0, 0.8, 1.2, VEAudioEffectTypeReverb,
                            room(0.5, 0.0, 0.5), 1.0);
  PASS(dry < -80.0 && tail > -70.0, "after a sound the room is heard "
       "(%.1f, %.1f)", dry, tail);
  PASS(is(wet - tail, 10.0, 1.5) && large > tail + 6.0 && bright > damped + 1.0,
       "more when it is wetter, larger and less damped (%.1f, %.1f, %.1f)",
       wet - tail, large - tail, bright - damped);

  double noise = levelWith(VETestNoiseWAV(1, 0.0), 6.0, 3.0, 5.0, 0, nil, 0.05);
  double some = levelWith(VETestNoiseWAV(1, 0.0), 6.0, 3.0, 5.0,
                          VEAudioEffectTypeNoiseReduction,
                          @{ @"strength": @0.3 }, 0.05);
  double much = levelWith(VETestNoiseWAV(1, 0.0), 6.0, 3.0, 5.0,
                          VEAudioEffectTypeNoiseReduction,
                          @{ @"strength": @1.0 }, 0.05);
  double kept = levelWith(tone, 3.0, 1.0, 2.0, VEAudioEffectTypeNoiseReduction,
                          @{ @"strength": @1.0 }, 1.0);
  PASS(some < noise - 4.0 && much < some - 6.0,
       "noise goes down, more at full strength (%.1f, %.1f, %.1f)", noise,
       some, much);
  PASS(is(kept - plain, 0.0, 1.0), "and a tone stays (%.1f)", kept - plain);

  double soft = levelWith(VETestNoiseWAV(1, 0.0), 6.0, 4.5, 6.0,
                          VEAudioEffectTypeNormalize, @{ @"target": @(-23.0) },
                          0.3);
  double loud = levelWith(VETestNoiseWAV(1, 0.0), 6.0, 4.5, 6.0,
                          VEAudioEffectTypeNormalize, @{ @"target": @(-23.0) },
                          0.6);
  double higher = levelWith(VETestNoiseWAV(1, 0.0), 6.0, 4.5, 6.0,
                            VEAudioEffectTypeNormalize,
                            @{ @"target": @(-17.0) }, 0.6);
  PASS(is(soft, loud, 1.5) && is(higher - loud, 6.0, 1.5),
       "two levels are brought to one, and to another when that is asked for "
       "(%.1f, %.1f, %.1f)", soft, loud, higher);
}

#pragma mark - Transitions

static VEMLTEngine *joined(NSString *transitionID, double seconds)
{
  VEProject *project = film();
  VEClip *first = clipOf(project, VETestToneMP4(), 0.0, 2.0);
  VEClip *second = clipOf(project, VETestCornersMP4(), 0.0, 2.0);
  VETransitionModel *transition =
    [VETransitionModel transitionWithID: transitionID durationSeconds: seconds];
  first.transitionOut = transition;
  [transition release];
  [project.timeline appendClipsToMain: @[ first, second ]];
  [project.timeline packMainTrack];
  return engineOf(project);
}

static void checkTransitions(void)
{
  NSData *next = VETestEnginePicture(joined(VETransitionCut, 1.0), 2.0, W, H);
  PASS(colourIn(next, 0.1, 0.1, 0.2, 0.2).r > 0.9
       && colourIn(next, 0.8, 0.1, 0.9, 0.2).g > 0.9,
       "a cut is a cut, not a dip");
  NSMutableArray<NSData *> *seen = [NSMutableArray array];
  for (NSString *transitionID in [VETransitionModel offeredTransitionIDs])
    {
      VEMLTEngine *engine = joined(transitionID, 1.0);
      double cut = [transitionID isEqualToString: VETransitionCut]
        || [engine duration] > 3.5 ? 2.0 : 1.5;
      NSData *middle = VETestEnginePicture(engine, cut + 0.12, W, H);
      double least = 255.0;
      for (NSData *other in seen)
        least = MIN(least, VETestPictureDifference(middle, other));
      PASS(least > 3.0, "%s looks like no other (%.1f)",
           transitionID.UTF8String, least);
      [seen addObject: middle];
      NSData *after = VETestEnginePicture(engine, [engine duration] - 0.3, W, H);
      PASS(colourIn(after, 0.1, 0.1, 0.2, 0.2).r > 0.9
           && colourIn(after, 0.8, 0.1, 0.9, 0.2).g > 0.9,
           "and ends with the next clip");
    }
}

#pragma mark - Stabilization

static double shaking(BOOL stabilized)
{
  VEProject *project = film();
  VEClip *clip = clipOf(project, VETestShakyMP4(), 0.0, 3.0);
  clip.stabilizationEnabled = stabilized;
  [project.timeline appendClipsToMain: @[ clip ]];
  VEMLTEngine *engine = engineOf(project);
  double sum = 0.0;
  NSData *last = nil;
  for (int frame = 25; frame < 60; frame++)
    {
      NSData *picture = VETestEnginePicture(engine, frame / 25.0, W, H);
      if (last != nil)
        sum += VETestPictureDifference(last, picture);
      last = picture;
    }
  return sum / 34.0;
}

static void checkStabilization(void)
{
  double before = shaking(NO), after = shaking(YES);
  PASS(before > 2.0 && after < before * 0.75,
       "a shaking picture shakes less when it is stabilized (%.1f, %.1f)",
       before, after);
}

#pragma mark - Titles

static NSData *title(NSDictionary *changes, double time)
{
  NSMutableDictionary *payload = [NSMutableDictionary dictionaryWithDictionary:
    @{ VETitleTextKey: @"Title", VETitleFontSizeKey: @40,
       VETitleColorHexKey: @"#FFFFFF" }];
  [payload addEntriesFromDictionary: changes];
  VEProject *project = film();
  [project.timeline appendClipsToMain:
    @[ clipOf(project, VETestGreyMP4(), 0.0, 3.0) ]];
  VEClip *clip = [[VEClip titleClipWithText: @"" durationSeconds: 3.0]
                   autorelease];
  clip.titlePayload = payload;
  [[project.timeline trackForKind: VETrackKindTitles] addClip: clip];
  return VETestEnginePicture(engineOf(project), time, W, H);
}

/* The middle of what is brighter than the grey, down the picture. */
static double heightOfText(NSData *picture)
{
  const unsigned char *p = [picture bytes];
  double sum = 0.0;
  int n = 0;
  for (int i = 0; i < W * H; i++)
    if (p[i * 3 + 1] > 200)
      {
        sum += (i / W + 0.5) / H;
        n++;
      }
  return n > 0 ? sum / n : -1.0;
}

static void checkTitles(void)
{
  NSData *plain = title(@{}, 1.5);
  NSDictionary<NSString *, id> *changes = @{
    VETitleTextKey: @"Words", VETitleFontNameKey: @"DejaVuSerif",
    VETitleFontSizeKey: @60, VETitleColorHexKey: @"#FF0000",
    VETitleBackgroundColorHexKey: @"#0000FF", VETitleAlignmentKey: @"left",
    VETitlePositionXKey: @0.25, VETitlePositionYKey: @0.2 };
  for (NSString *key in changes)
    {
      double difference = VETestPictureDifference(plain,
        title(@{ key: changes[key] }, 1.5));
      PASS(difference > 0.5, "the title's %s changes it (%.1f)",
           key.UTF8String, difference);
    }

  Colour c = colourIn(title(@{ VETitleBackgroundColorHexKey: @"#0000FF",
                               VETitleBackgroundAlphaKey: @0.5 }, 1.5),
                      0.0, 0.0, 0.1, 0.1);
  PASS(is(c.r, 0.2, 0.03) && is(c.b, 0.7, 0.03),
       "half a background is half there (%.2f %.2f %.2f)", c.r, c.g, c.b);

  NSDictionary *fades = @{ VETitleBackgroundColorHexKey: @"#FFFFFF",
    VETitleFadeInSecondsKey: @1.0, VETitleFadeOutSecondsKey: @1.0 };
  double in = light(colourIn(title(fades, 0.48), 0.0, 0.0, 0.1, 0.1));
  double on = light(colourIn(title(fades, 1.5), 0.0, 0.0, 0.1, 0.1));
  double out = light(colourIn(title(fades, 2.48), 0.0, 0.0, 0.1, 0.1));
  PASS(is(in, 0.7, 0.04) && on > 0.98 && is(out, 0.7, 0.04),
       "it fades in and out (%.2f, %.2f, %.2f)", in, on, out);

  /* Orange, so that no two of its parts can be mistaken for each other. */
  NSDictionary *rising = @{ VETitleBackgroundColorHexKey: @"#C06000",
    VETitleBackgroundAlphaKey: @1.0, VETitleAnimationDurationKey: @2.0 };
  NSData *start = title(rising, 0.0);
  double half = heightOfText(title(rising, 1.28));
  double there = heightOfText(title(rising, 2.5));
  c = colourIn(start, 0.0, 0.0, 0.1, 0.1);
  PASS(heightOfText(start) < 0.0 && is(there, 0.5, 0.05)
       && is(half - there, 0.36, 0.05),
       "an animated title comes up from below (%.2f, %.2f)", half, there);
  PASS(is(c.r, 0.75, 0.03) && is(c.g, 0.38, 0.03) && c.b < 0.03,
       "over its background, which stands still (%.2f %.2f %.2f)",
       c.r, c.g, c.b);
  PASS(VETestPictureDifference(title(rising, 2.5),
         title(@{ VETitleBackgroundColorHexKey: @"#C06000",
                  VETitleBackgroundAlphaKey: @1.0 }, 2.5)) < 0.5,
       "and ends like one that is not");
}

static void checkTitleStyles(void)
{
  PASS([[VETitleTemplate allTemplates] count] >= 5, "there are styles (%lu)",
       (unsigned long)[[VETitleTemplate allTemplates] count]);
  NSMutableArray<NSData *> *seen = [NSMutableArray array];
  for (VETitleTemplate *style in [VETitleTemplate allTemplates])
    {
      VEProject *project = film();
      project.settings.width = 1920;
      project.settings.height = 1080;
      [project.timeline appendClipsToMain:
        @[ clipOf(project, VETestGreyMP4(), 0.0, 3.0) ]];
      VEClip *clip = [[VEClip titleClipWithText: @"Some Text"
                                durationSeconds: 3.0
                                  usingTemplate: style] autorelease];
      [[project.timeline trackForKind: VETrackKindTitles] addClip: clip];
      VEMLTEngine *engine = engineOf(project);
      NSMutableData *pictures = [NSMutableData data];
      /* Two of them differ only in how they come in. */
      for (int i = 0; i < 2; i++)
        [pictures appendData:
          VETestEnginePicture(engine, i ? 1.5 : 0.6, W, H)];
      double least = 255.0;
      for (NSData *other in seen)
        least = MIN(least, VETestPictureDifference(pictures, other));
      PASS(least > 0.5, "the style %s looks like no other (%.1f)",
           style.templateID.UTF8String, least);
      [seen addObject: pictures];
    }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  checkEffects();
  checkEveryNumber();
  checkSoundEffects();
  checkTransitions();
  checkStabilization();
  checkTitles();
  checkTitleStyles();
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
