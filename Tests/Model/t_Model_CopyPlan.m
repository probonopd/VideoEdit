/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which frames of a film an export may copy from the files instead of
 * encoding them again, and why not the others: only pictures that the film
 * shows unchanged, only from where a decoder can begin, only up to where
 * the stream can end, and never so that copied and encoded pictures need
 * different parameter sets unless that was asked for. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEClip.h"
#import "VEClip+Zoom.h"
#import "VECopyPlan.h"
#import "VECopySource.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VEKeyframes.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VESubtitle.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VETransitionModel.h"

/* What ffprobe would write about a file of 30 pictures a second with a key
 * picture every `group` pictures. bframes: I P B B P B B with the P before
 * its B pictures in the file; open: the group's last two pictures are
 * stored after the next key picture. */
static NSString *Probe(int frames, int group, BOOL bframes, BOOL open,
                       NSString *stream, int bytes)
{
  NSMutableArray *order = [NSMutableArray array];
  for (int g = 0; g < frames; g += group)
    {
      int end = MIN(frames, g + group);
      [order addObject: @(g)];
      if (open && g > 0)
        {
          [order addObject: @(g - 2)];
          [order addObject: @(g - 1)];
        }
      int last = open && end < frames ? end - 2 : end;
      int n = g + 1;
      if (bframes)
        for (; n + 2 < last; n += 3)
          {
            [order addObject: @(n + 2)];
            [order addObject: @(n)];
            [order addObject: @(n + 1)];
          }
      for (; n < last; n++)
        [order addObject: @(n)];
    }
  NSMutableString *text = [NSMutableString string];
  for (NSUInteger d = 0; d < [order count]; d++)
    {
      int n = [order[d] intValue];
      [text appendFormat: @"packet|stream_index=0|pts_time=%.6f|"
            @"dts_time=%.6f|size=%d|flags=%@\n", 5.0 + n / 30.0,
            5.0 + ((double)d - 2) / 30.0, bytes,
            n % group == 0 ? @"K__" : @"___"];
    }
  [text appendFormat: @"stream|index=0|%@|disposition:attached_pic=0\n",
        stream];
  return text;
}

static NSString * const kH264 =
  @"codec_name=h264|profile=High|width=1920|height=1080|"
  @"sample_aspect_ratio=1:1|pix_fmt=yuv420p|level=40|color_range=tv|"
  @"color_space=bt709|color_transfer=bt709|color_primaries=bt709|"
  @"field_order=progressive|r_frame_rate=30/1";

/* The times of the packets that a probe output flags as key pictures. */
static NSArray<NSNumber *> *KeyTimes(NSString *probe)
{
  NSMutableArray<NSNumber *> *times = [NSMutableArray array];
  for (NSString *line in [probe componentsSeparatedByString: @"\n"])
    {
      NSRange time = [line rangeOfString: @"pts_time="];
      if (![line hasPrefix: @"packet|"] || time.location == NSNotFound
          || [line rangeOfString: @"flags=K"].location == NSNotFound)
        continue;
      [times addObject:
        @([[line substringFromIndex: NSMaxRange(time)] doubleValue])];
    }
  return times;
}

/* A file all of whose key pictures are IDR pictures. */
static VECopySource *Source(NSString *path, NSString *probe)
{
  VECopySource *source =
    [VECopySource sourceWithPath: path probeOutput: probe];
  [source confirmKeyPicturesAtTimes: KeyTimes(probe)];
  return source;
}

/* 20 s, a group of pictures every 2 s, no reordering, x264-like: our
 * encoder can go on with it. */
static VECopySource *Plain(NSString *path)
{
  VECopySource *source = Source(path, Probe(600, 60, NO, NO, kH264, 20000));
  source.parameterSetsID = @"aa";
  source.continuingEncoderArguments = @[ @"-c:v", @"libx264" ];
  return source;
}

static VEProject *Film(void)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 30.0;
  project.settings.width = 1920;
  project.settings.height = 1080;
  return project;
}

static VEClip *Add(VEProject *project, NSString *path, double from, double to)
{
  VEMediaAsset *asset = nil;
  for (VEMediaAsset *known in project.assets)
    if ([[known.fileURL path] isEqualToString: path])
      asset = known;
  if (asset == nil)
    {
      asset = [[VEMediaAsset new] autorelease];
      asset.fileURL = [NSURL fileURLWithPath: path];
      asset.mediaType = VEMediaTypeVideo;
      asset.durationSeconds = 20.0;
      [project addAsset: asset];
    }
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = from;
  clip.sourceOut = to;
  [project.timeline appendClipsToMain: @[ clip ]];
  return clip;
}

static VECopyRequest *Request(void)
{
  VECopyRequest *request = [[VECopyRequest new] autorelease];
  request.width = 1920;
  request.height = 1080;
  request.fps = 30.0;
  request.codec = @"h264";
  return request;
}

static VECopyPlan *PlanWith(VEProject *project, VECopyRequest *request,
                            NSArray<VECopySource *> *sources, BOOL mixes)
{
  NSMutableDictionary *byPath = [NSMutableDictionary dictionary];
  for (VECopySource *source in sources)
    byPath[source.path] = source;
  return [VECopyPlan planForProject: project request: request
                            sources: byPath mixesEncoders: mixes];
}

static VECopyPlan *Plan(VEProject *project, VECopySource *source)
{
  return PlanWith(project, Request(), @[ source ], NO);
}

/* "e30 c480@60 e90": encoded and copied stretches with their lengths, and
 * the source picture a copy begins with. */
static NSString *Shape(VECopyPlan *plan)
{
  NSMutableArray *parts = [NSMutableArray array];
  NSInteger next = 0;
  for (VECopyStretch *stretch in plan.stretches)
    {
      if (stretch.firstFrame != next)
        return @"the stretches do not follow each other";
      next += stretch.frameCount;
      [parts addObject: [stretch isCopied]
        ? [NSString stringWithFormat: @"c%ld@%ld", (long)stretch.frameCount,
                    (long)stretch.sourceFrame]
        : [NSString stringWithFormat: @"e%ld", (long)stretch.frameCount]];
    }
  if (next != plan.frameCount)
    return @"the stretches do not make the film";
  return [parts componentsJoinedByString: @" "];
}

static NSString *ReasonOfFirst(VECopyPlan *plan)
{
  return [[plan.stretches firstObject] reason];
}

static void CheckSources(void)
{
  VECopySource *plain = Plain(@"/a.mp4");
  PASS(plain.reasonAgainstCopying == nil && plain.frameCount == 600
       && plain.reorderDepth == 0 && plain.level == 40
       && [plain.codec isEqualToString: @"h264"]
       && plain.rateNumerator == 30 && plain.rateDenominator == 1,
       "a file is read (%s)", [plain.reasonAgainstCopying UTF8String]);
  PASS(fabs([plain timeOfFrame: 60] - 7.0) < 1e-6
       && fabs(plain.firstTime - 5.0) < 1e-6,
       "its pictures have the file's own times");
  PASS([plain canBeginAtFrame: 0] && [plain canBeginAtFrame: 60]
       && ![plain canBeginAtFrame: 61]
       && [plain beginningAtOrAfterFrame: 1] == 60
       && [plain beginningAtOrAfterFrame: 541] == NSNotFound,
       "a copy begins at a key picture");
  PASS([plain canEndBeforeFrame: 77] && [plain endAtOrBeforeFrame: 77] == 77
       && [plain canEndBeforeFrame: 600],
       "without reordering a copy can end anywhere");
  PASS(fabs([plain bitrateFromFrame: 0 count: 60] - 20000 * 8 * 30) < 1.0,
       "the bitrate of a stretch is known");

  VECopySource *reordered =
    Source(@"/b.mp4", Probe(600, 60, YES, NO, kH264, 20000));
  PASS(reordered.reasonAgainstCopying == nil && reordered.reorderDepth == 1
       && [reordered canBeginAtFrame: 60],
       "pictures that are stored out of order are counted as shown (%s)",
       [reordered.reasonAgainstCopying UTF8String]);
  /* 0 | 3 1 2 | 6 4 5: after picture 0 and after each three. */
  PASS([reordered canEndBeforeFrame: 1] && ![reordered canEndBeforeFrame: 2]
       && ![reordered canEndBeforeFrame: 3] && [reordered canEndBeforeFrame: 4]
       && [reordered endAtOrBeforeFrame: 9] == 7,
       "with reordering a copy ends only where no later picture is missing");

  VECopySource *open = Source(@"/c.mp4", Probe(600, 60, NO, YES, kH264, 20000));
  PASS([open.reasonAgainstCopying rangeOfString: @"open group"].location
         != NSNotFound && open.frameCount == 0,
       "a file with open groups of pictures is not copied at all (%s)",
       [open.reasonAgainstCopying UTF8String]);

  /* A key picture is one only when it was confirmed. */
  NSString *doubted = Probe(600, 60, NO, NO, kH264, 20000);
  VECopySource *unconfirmed =
    [VECopySource sourceWithPath: @"/d.mp4" probeOutput: doubted];
  PASS(unconfirmed.reasonAgainstCopying == nil
       && ![unconfirmed canBeginAtFrame: 0]
       && ![unconfirmed canBeginAtFrame: 60],
       "no picture is a beginning before the key pictures are confirmed");
  NSArray<NSNumber *> *marked = KeyTimes(doubted);
  [unconfirmed confirmKeyPicturesAtTimes: @[ marked[2], marked[0] ]];
  PASS([unconfirmed canBeginAtFrame: 0] && ![unconfirmed canBeginAtFrame: 60]
       && [unconfirmed canBeginAtFrame: 120]
       && [unconfirmed beginningAtOrAfterFrame: 1] == 120,
       "a key picture that later pictures look behind is none (%d %d %d "
       "%ld)", [unconfirmed canBeginAtFrame: 0],
       [unconfirmed canBeginAtFrame: 60], [unconfirmed canBeginAtFrame: 120],
       (long)[unconfirmed beginningAtOrAfterFrame: 1]);
  const uint8_t one[] = { 0,0,0,1, 0x67,1,2, 0,0,0,1, 0x68,3, 0,0,0,1,
                          0x67,1,2, 0,0,0,1, 0x68,3 };
  const uint8_t two[] = { 0,0,0,1, 0x67,1,2, 0,0,0,1, 0x68,3, 0,0,0,1,
                          0x67,1,9, 0,0,0,1, 0x68,3 };
  PASS([VECopySource hasOneParameterSetOfEachKindInAnnexB:
          [NSData dataWithBytes: one length: sizeof(one)] codec: @"h264"]
       && ![VECopySource hasOneParameterSetOfEachKindInAnnexB:
             [NSData dataWithBytes: two length: sizeof(two)] codec: @"h264"],
       "parameter sets that are repeated are one, others are not");

  NSString *probe = Probe(90, 30, NO, NO, kH264, 100);
  NSString *late = [probe stringByReplacingOccurrencesOfString:
    @"pts_time=5.500000" withString: @"pts_time=5.515000"];
  PASS([Source(@"/v", late).reasonAgainstCopying rangeOfString: @"variable"]
         .location != NSNotFound, "a variable frame rate is a reason");
  NSMutableArray *lines = [[[probe componentsSeparatedByString: @"\n"]
                             mutableCopy] autorelease];
  [lines removeObjectAtIndex: 40];
  PASS(Source(@"/m", [lines componentsJoinedByString: @"\n"])
         .reasonAgainstCopying != nil, "a missing picture is a reason");
  PASS(Source(@"/r", [probe stringByAppendingString:
         @"side_data|rotation=-90\n"]).reasonAgainstCopying != nil
       && Source(@"/r", [probe stringByReplacingOccurrencesOfString:
         @"|disposition" withString: @"|tag:rotate=90|disposition"])
           .reasonAgainstCopying != nil,
       "turned pictures are a reason");
  PASS(Source(@"/i", [probe stringByReplacingOccurrencesOfString:
         @"progressive" withString: @"tt"]).reasonAgainstCopying != nil,
       "interlaced pictures are a reason");
  PASS(Source(@"/s", [probe stringByReplacingOccurrencesOfString:
         @"ratio=1:1" withString: @"ratio=4:3"]).reasonAgainstCopying != nil,
       "pixels that are not square are a reason");
  PASS(Source(@"/2", [probe stringByAppendingString:
         @"stream|index=1|codec_name=h264|disposition:attached_pic=0\n"])
         .reasonAgainstCopying != nil
       && Source(@"/2", [probe stringByAppendingString:
         @"stream|index=1|codec_name=mjpeg|disposition:attached_pic=1\n"])
         .reasonAgainstCopying == nil,
       "a second picture stream is a reason, a cover picture is none");
  PASS(Source(@"/e", @"").reasonAgainstCopying != nil
       && Source(@"/e", nil).frameCount == 0,
       "a file that could not be read is no source");
}

static void CheckStream(void)
{
  const char sei[] = "x264 - core 164 r3108 - H.264/MPEG-4 AVC codec - "
    "options: cabac=1 ref=3 deblock=1:0:0 subme=7 psy=1 psy_rd=1.00:0.00 "
    "mixed_ref=1 trellis=1 8x8dct=1 cqm=0 chroma_qp_offset=-2 interlaced=0 "
    "bframes=3 b_pyramid=2 direct=1 weightb=1 open_gop=0 weightp=2 "
    "keyint=250 rc=crf mbtree=1 crf=16.0 qcomp=0.60";
  NSMutableData *stream = [NSMutableData data];
  const uint8_t code[] = { 0, 0, 0, 1 };
  const uint8_t sps[] = { 0x67, 0x64, 0x00, 0x28, 0xac };
  const uint8_t pps[] = { 0x68, 0xeb, 0xe1 };
  const uint8_t user[] = { 0x06, 0x05, 0xff };
  const uint8_t picture[] = { 0x65, 0x88, 0x84, 0x67, 0x64, 0x00, 0x00, 0x01,
                              0x68, 0x01 };
  [stream appendBytes: code length: 4];
  [stream appendBytes: sps length: sizeof(sps)];
  [stream appendBytes: code length: 4];
  [stream appendBytes: pps length: sizeof(pps)];
  [stream appendBytes: code + 1 length: 3];
  [stream appendBytes: user length: sizeof(user)];
  [stream appendBytes: sei length: sizeof(sei)];
  [stream appendBytes: code length: 4];
  [stream appendBytes: picture length: sizeof(picture)];

  NSMutableData *sets = [NSMutableData data];
  [sets appendBytes: code length: 4];
  [sets appendBytes: sps length: sizeof(sps)];
  [sets appendBytes: code length: 4];
  [sets appendBytes: pps length: sizeof(pps)];
  PASS_EQUAL([VECopySource parameterSetsInAnnexB: stream], sets,
             "the parameter sets before the first picture are found");
  PASS([VECopySource parameterSetsInAnnexB:
         [NSData dataWithBytes: picture length: 3]] == nil,
       "none where there are none");

  NSDictionary *options = [VECopySource x264OptionsInAnnexB: stream];
  PASS([options[@"core"] isEqualToString: @"164"]
       && [options[@"cabac"] isEqualToString: @"1"]
       && [options[@"psy_rd"] isEqualToString: @"1.00:0.00"]
       && [options[@"crf"] isEqualToString: @"16.0"]
       && [options[@"qcomp"] isEqualToString: @"0.60"],
       "what x264 notes about its settings is read");
  PASS([VECopySource x264OptionsInAnnexB: sets] == nil,
       "a stream of another encoder has no such note");

  NSString *parameters = [VECopySource x264ParametersForOptions: options
                                                          level: 40];
  NSArray *given = [parameters componentsSeparatedByString: @":"];
  PASS([given containsObject: @"cabac=1"] && [given containsObject: @"ref=3"]
       && [given containsObject: @"bframes=3"]
       && [given containsObject: @"b-pyramid=2"]
       && [given containsObject: @"weightp=2"]
       && [given containsObject: @"8x8dct=1"]
       && [given containsObject: @"psy-rd=1.00,0.00"]
       && [given containsObject: @"subme=7"]
       && [given containsObject: @"level=4.0"]
       && [given containsObject: @"crf=16.0"],
       "an encoder is set as the stream's was (%s)", [parameters UTF8String]);
  PASS([parameters rangeOfString: @"chroma"].location == NSNotFound,
       "but for the colour offset, which x264 works out again");
  NSMutableDictionary *rate = [[options mutableCopy] autorelease];
  rate[@"rc"] = @"abr";
  NSString *forRate = [VECopySource x264ParametersForOptions: rate level: 40];
  PASS(forRate != nil && [forRate rangeOfString: @"crf"].location == NSNotFound,
       "a stream made for a bitrate asks for no quality");
  NSMutableDictionary *odd = [[options mutableCopy] autorelease];
  odd[@"interlaced"] = @"tff";
  PASS([VECopySource x264ParametersForOptions: odd level: 40] == nil
       && [VECopySource x264ParametersForOptions: @{} level: 40] == nil
       && [VECopySource x264ParametersForOptions: nil level: 40] == nil,
       "settings that are not understood are not guessed at");
}

static void CheckCuts(void)
{
  VECopySource *plain = Plain(@"/a.mp4");
  VEProject *whole = Film();
  Add(whole, @"/a.mp4", 0.0, 20.0);
  VECopyPlan *plan = Plan(whole, plain);
  PASS_EQUAL(Shape(plan), @"c600@0", "an untouched film is copied whole");
  PASS(plan.copiedFrames == 600 && plan.encodedFrames == 0
       && plan.reason == nil && !plan.needsParameterSetsInStream
       && [plan.codec isEqualToString: @"h264"],
       "and nothing of it is encoded");

  VEProject *trimmed = Film();
  Add(trimmed, @"/a.mp4", 3.5, 17.5);
  plan = Plan(trimmed, plain);
  PASS_EQUAL(Shape(plan), @"e15 c405@120",
             "a cut inside a group is encoded up to the next key picture, "
             "and the end is copied up to the cut");
  PASS([ReasonOfFirst(plan) rangeOfString: @"begin"].location != NSNotFound,
       "and the plan says why (%s)", [ReasonOfFirst(plan) UTF8String]);

  VECopySource *reordered =
    Source(@"/b.mp4", Probe(600, 60, YES, NO, kH264, 20000));
  reordered.continuingEncoderArguments = @[ @"-c:v", @"libx264" ];
  VEProject *other = Film();
  Add(other, @"/b.mp4", 3.5, 17.5);
  /* Pictures 105 to 524; the last clean end at or before 525 is 523. */
  PASS_EQUAL(Shape(Plan(other, reordered)), @"e15 c403@120 e2",
             "with reordered pictures the copy ends where no picture needs "
             "a later one");

  VEProject *cuts = Film();
  Add(cuts, @"/a.mp4", 2.0, 6.0);
  Add(cuts, @"/a.mp4", 6.0, 8.0);
  Add(cuts, @"/a.mp4", 10.5, 14.0);
  PASS_EQUAL(Shape(Plan(cuts, plain)), @"c180@60 e45 c60@360",
             "clips that go on where the last one ended are one copy");

  VEProject *shortClip = Film();
  Add(shortClip, @"/a.mp4", 0.0, 10.0);
  Add(shortClip, @"/a.mp4", 10.5, 11.5);
  PASS_EQUAL(Shape(Plan(shortClip, plain)), @"c300@0 e30",
             "a clip without a key picture is encoded");

  VEProject *beyond = Film();
  Add(beyond, @"/a.mp4", 15.0, 22.0);
  PASS_EQUAL(Shape(Plan(beyond, plain)), @"e30 c120@480 e60",
             "what a file does not have is not copied from it");
}

static void CheckReasons(void)
{
  VECopySource *plain = Plain(@"/a.mp4");
  VEProject *project = Film();
  VEClip *clip = Add(project, @"/a.mp4", 0.0, 20.0);

  struct { NSString *name; void (^change)(void); void (^undo)(void); }
  changes[] = {
    { @"speed", ^{ clip.speed = 2.0; clip.sourceOut = 40.0; },
      ^{ clip.speed = 1.0; clip.sourceOut = 20.0; } },
    { @"reverse", ^{ clip.reversed = YES; }, ^{ clip.reversed = NO; } },
    { @"freeze", ^{ clip.frozen = YES; }, ^{ clip.frozen = NO; } },
    { @"opacity", ^{ clip.opacity = 0.5; }, ^{ clip.opacity = 1.0; } },
    { @"flip", ^{ clip.flipHorizontal = YES; },
      ^{ clip.flipHorizontal = NO; } },
    { @"rotation", ^{ clip.rotationDegrees = 90.0; },
      ^{ clip.rotationDegrees = 0.0; } },
    { @"fill", ^{ clip.fillsFrame = YES; }, ^{ clip.fillsFrame = NO; } },
    { @"motion", ^{ clip.autoMotionPreset = VEAutoMotionPresetSlowZoomIn; },
      ^{ clip.autoMotionPreset = VEAutoMotionPresetNone; } },
    { @"blend", ^{ clip.blendMode = VEBlendModeScreen; },
      ^{ clip.blendMode = VEBlendModeNormal; } },
    { @"stabilization", ^{ clip.stabilizationEnabled = YES; },
      ^{ clip.stabilizationEnabled = NO; } },
    { @"effect", ^{
        [clip.effects addObject:
          [[VEEffectCatalog freshEffectWithID: @"brightness"] autorelease]]; },
      ^{ [clip.effects removeAllObjects]; } },
  };
  for (size_t i = 0; i < sizeof(changes) / sizeof(changes[0]); i++)
    {
      changes[i].change();
      VECopyPlan *plan = Plan(project, plain);
      PASS(plan.copiedFrames == 0 && [plan.reason length] > 0
           && [plan.stretches count] == 1,
           "%s: nothing is copied (%s)", [changes[i].name UTF8String],
           [plan.reason UTF8String]);
      changes[i].undo();
    }
  PASS_EQUAL(Shape(Plan(project, plain)), @"c600@0",
             "and without them all of it is");

  /* Sound is rendered anyway. */
  clip.volume = 0.5;
  clip.muted = YES;
  clip.fadeInSeconds = 1.0;
  clip.audioGain = 2.0;
  PASS_EQUAL(Shape(Plan(project, plain)), @"c600@0",
             "what only changes the sound changes no picture");

  struct { NSString *name; NSString *from; NSString *to; } files[] = {
    { @"another codec", @"codec_name=h264", @"codec_name=vp9" },
    { @"HEVC for H.264", @"codec_name=h264|profile=High",
      @"codec_name=hevc|profile=Main" },
    { @"a profile few players have", @"profile=High",
      @"profile=High 4:4:4 Predictive" },
    { @"ten bits", @"pix_fmt=yuv420p", @"pix_fmt=yuv420p10le" },
    { @"a level above the size's", @"level=40", @"level=52" },
    { @"another size", @"width=1920|height=1080", @"width=1280|height=720" },
    { @"another frame rate", @"r_frame_rate=30/1", @"r_frame_rate=25/1" },
    { @"nearly the frame rate", @"r_frame_rate=30/1",
      @"r_frame_rate=30000/1001" },
    { @"the full range", @"color_range=tv", @"color_range=pc" },
    { @"BT.601", @"color_space=bt709", @"color_space=smpte170m" },
    { @"HDR", @"color_transfer=bt709", @"color_transfer=smpte2084" },
  };
  for (size_t i = 0; i < sizeof(files) / sizeof(files[0]); i++)
    {
      NSString *stream = [kH264 stringByReplacingOccurrencesOfString:
        files[i].from withString: files[i].to];
      double step = [files[i].to hasSuffix: @"25/1"] ? 0 : 0;
      (void)step;
      VECopySource *source =
        Source(@"/a.mp4", Probe(600, 60, NO, NO, stream, 20000));
      /* The packets of the probe are 30 a second. */
      if ([files[i].to rangeOfString: @"r_frame_rate"].location != NSNotFound
          && source.reasonAgainstCopying != nil)
        {
          PASS(YES, "%s: not copied (not even)", [files[i].name UTF8String]);
          continue;
        }
      source.continuingEncoderArguments = @[ @"x" ];
      VECopyPlan *plan = Plan(project, source);
      PASS(plan.copiedFrames == 0 && [plan.reason length] > 0,
           "%s: nothing is copied (%s)", [files[i].name UTF8String],
           [plan.reason UTF8String]);
    }
  NSString *silent = [[[kH264
    stringByReplacingOccurrencesOfString: @"color_range=tv"
                              withString: @"color_range=unknown"]
    stringByReplacingOccurrencesOfString: @"color_space=bt709"
                              withString: @"color_space=unknown"]
    stringByReplacingOccurrencesOfString: @"=bt709" withString: @"=unknown"];
  PASS_EQUAL(Shape(Plan(project, Source(@"/a.mp4",
               Probe(600, 60, NO, NO, silent, 20000)))), @"c600@0",
             "a Full HD file that does not name its colours has the film's");

  VECopySource *hevc = Source(@"/a.mp4", Probe(600, 60, NO, NO,
    [kH264 stringByReplacingOccurrencesOfString: @"codec_name=h264|profile=High"
                                     withString: @"codec_name=hevc|profile=Main"]
    , 20000));
  VECopyRequest *request = Request();
  request.codec = @"hevc";
  PASS_EQUAL(Shape(PlanWith(project, request, @[ hevc ], NO)), @"c600@0",
             "HEVC is copied into a film that is to be HEVC");

  request = Request();
  request.obstacle = @"a watermark lies on every picture";
  PASS(PlanWith(project, request, @[ plain ], NO).copiedFrames == 0,
       "nothing is copied under a watermark");
  request = Request();
  request.width = 1080;
  request.height = 1920;
  PASS(PlanWith(project, request, @[ plain ], NO).copiedFrames == 0,
       "nor into a film of another shape");
  request = Request();
  request.codec = @"vp9";
  PASS(PlanWith(project, request, @[ plain ], NO).copiedFrames == 0
       && [[VECopyPlan pathsOfSourcesForProject: project request: request]
            count] == 0,
       "nor into another codec, and no file is read for that");
  PASS_EQUAL([VECopyPlan pathsOfSourcesForProject: project request: Request()],
             @[ @"/a.mp4" ], "the storyline's files are the ones to read");
  PASS(PlanWith(project, Request(), @[], NO).copiedFrames == 0,
       "a file that was not read is not copied");

  /* 20000 bytes a picture are 4.8 Mbit/s. */
  request = Request();
  request.bitsPerSecond = 4000000;
  VECopyPlan *plan = PlanWith(project, request, @[ plain ], NO);
  PASS(plan.copiedFrames == 0
       && [plan.reason rangeOfString: @"bits"].location != NSNotFound,
       "a stretch with more bits than were asked for is encoded (%s)",
       [plan.reason UTF8String]);
  request.bitsPerSecond = 5000000;
  PASS(PlanWith(project, request, @[ plain ], NO).copiedFrames == 600,
       "one with fewer is copied");
  PASS(PlanWith(project, Request(), @[ plain ], NO).copiedFrames == 600,
       "and any when only quality was asked for");
}

static void CheckPlaces(void)
{
  VECopySource *plain = Plain(@"/a.mp4");
  VEProject *project = Film();
  VEClip *clip = Add(project, @"/a.mp4", 0.0, 20.0);

  VEClip *title = [[VEClip titleClipWithText: @"Ctrl+S" durationSeconds: 2.0]
                    autorelease];
  title.timelineStart = 5.0;
  VETrack *titles = [project.timeline trackForKind: VETrackKindTitles];
  [titles addClip: title];
  /* Frames 148 to 211 are under it; 120 and 240 begin groups. */
  PASS_EQUAL(Shape(Plan(project, plain)), @"c148@0 e92 c360@240",
             "under a title the frames are encoded, from where it begins "
             "to the next key picture after it");
  titles.hidden = YES;
  PASS_EQUAL(Shape(Plan(project, plain)), @"c600@0",
             "a hidden title changes nothing");
  titles.hidden = NO;
  [titles removeClip: title];
  project.timeline.mainTrack.hidden = YES;
  PASS_EQUAL(Shape(Plan(project, plain)), @"e600",
             "nothing of a hidden storyline is copied");
  project.timeline.mainTrack.hidden = NO;

  VESubtitle *subtitle = [[VESubtitle new] autorelease];
  subtitle.startTime = 16.0;
  subtitle.endTime = 30.0;
  subtitle.text = @"Words";
  [project addSubtitle: subtitle];
  PASS_EQUAL(Shape(Plan(project, plain)), @"c478@0 e122",
             "and so they are under a subtitle");
  [project removeSubtitleWithID: subtitle.uniqueID];

  [clip zoomToArea: NSMakeRect(200, 200, 960, 540) atTime: 9.0
        forSeconds: 2.0 frameSize: NSMakeSize(1920, 1080)];
  VECopyPlan *plan = Plan(project, plain);
  VECopyStretch *middle = [plan.stretches count] == 3 ? plan.stretches[1] : nil;
  PASS(middle != nil && ![middle isCopied] && middle.firstFrame < 270
       && middle.firstFrame > 180
       && middle.firstFrame + middle.frameCount > 330
       && middle.firstFrame + middle.frameCount <= 480
       && [plan.stretches[0] isCopied] && [plan.stretches[2] isCopied],
       "of a clip with a zoom only the zoom is encoded (%s)",
       [Shape(plan) UTF8String]);
  for (VEKeyframes *track in [clip allKeyframeTracks])
    for (NSNumber *time in [track keyTimes])
      [track removeValueAtTime: [time doubleValue]];
  PASS_EQUAL(Shape(Plan(project, plain)), @"c600@0",
             "and without the zoom nothing");

  [clip.scaleKeyframes setValue: 1.0 atTime: 2.0];
  [clip.scaleKeyframes setValue: 1.0 atTime: 8.0];
  PASS_EQUAL(Shape(Plan(project, plain)), @"c600@0",
             "keys that hold the picture at rest change nothing");
  [clip.scaleKeyframes setStyleForAllKeys: VEKeyframeStyleSmooth];
  PASS(Plan(project, plain).encodedFrames >= 180,
       "but a curve between them is not trusted");
  [clip.scaleKeyframes setStyleForAllKeys: VEKeyframeStyleLinear];
  [clip.scaleKeyframes removeValueAtTime: 2.0];
  [clip.scaleKeyframes removeValueAtTime: 8.0];
  [clip.scaleKeyframes setValue: 1.0 atTime: 12.0];
  [clip.scaleKeyframes setValue: 1.5 atTime: 14.0];
  PASS_EQUAL(Shape(Plan(project, plain)), @"c358@0 e242",
             "a value that stays changed changes the rest of the clip");
  [clip.scaleKeyframes removeValueAtTime: 12.0];
  [clip.scaleKeyframes removeValueAtTime: 14.0];

  clip.opacityFadeInDuration = 1.0;
  PASS_EQUAL(Shape(Plan(project, plain)), @"e60 c540@60",
             "a fade from black is encoded, the rest copied");
  clip.opacityFadeInDuration = 0.0;

  clip.transitionOut = [[VETransitionModel transitionWithID: @"dissolve"
                                            durationSeconds: 1.0] autorelease];
  Add(project, @"/a.mp4", 0.0, 10.0);
  [project.timeline packMainTrack];
  plan = Plan(project, plain);
  VECopyStretch *mix = [plan.stretches count] == 3 ? plan.stretches[1] : nil;
  PASS(mix != nil && ![mix isCopied] && mix.firstFrame <= 570
       && mix.firstFrame + mix.frameCount >= 600
       && plan.frameCount == 870,
       "a transition is encoded with what it mixes (%s)",
       [Shape(plan) UTF8String]);
}

static void CheckStreams(void)
{
  VEProject *project = Film();
  Add(project, @"/a.mp4", 3.5, 17.5);
  VECopySource *foreign = Source(@"/a.mp4", Probe(600, 60, NO, NO, kH264, 2e4));
  foreign.parameterSetsID = @"bb";
  VECopyPlan *plan = PlanWith(project, Request(), @[ foreign ], NO);
  PASS(plan.copiedFrames == 0
       && [plan.reason rangeOfString: @"parameter sets"].location != NSNotFound,
       "frames of our encoder are not put among those of an encoder that "
       "it cannot continue (%s)", [plan.reason UTF8String]);
  plan = PlanWith(project, Request(), @[ foreign ], YES);
  PASS([Shape(plan) isEqualToString: @"e15 c405@120"]
       && plan.needsParameterSetsInStream && plan.encoderArguments == nil,
       "unless a film may change its parameter sets on the way");

  VEProject *aligned = Film();
  Add(aligned, @"/a.mp4", 4.0, 16.0);
  plan = PlanWith(aligned, Request(), @[ foreign ], NO);
  PASS([Shape(plan) isEqualToString: @"c360@120"]
       && !plan.needsParameterSetsInStream,
       "a film that is only cut where groups begin is copied from any "
       "encoder's file");

  VECopySource *ours = Plain(@"/a.mp4");
  plan = PlanWith(project, Request(), @[ ours ], NO);
  PASS([Shape(plan) isEqualToString: @"e15 c405@120"]
       && !plan.needsParameterSetsInStream
       && [plan.encoderArguments isEqualToArray: ours.continuingEncoderArguments],
       "our encoder goes on with a file whose parameter sets it can write");

  /* Two files of the same kind, and one of another. */
  VEProject *three = Film();
  Add(three, @"/a.mp4", 0.0, 10.0);
  Add(three, @"/b.mp4", 0.0, 6.0);
  Add(three, @"/c.mp4", 0.0, 4.0);
  VECopySource *b = Plain(@"/b.mp4");
  VECopySource *c = Plain(@"/c.mp4");
  c.parameterSetsID = @"cc";
  plan = PlanWith(three, Request(), @[ ours, b, c ], NO);
  PASS_EQUAL(Shape(plan), @"c300@0 c180@0 e120",
             "files with the same parameter sets are copied together, one "
             "with others is encoded");
  plan = PlanWith(three, Request(), @[ ours, b, c ], YES);
  PASS([Shape(plan) isEqualToString: @"c300@0 c180@0 c120@0"]
       && plan.needsParameterSetsInStream,
       "or all are copied when the film may change them");

  VECopySource *hevcA = Source(@"/a.mp4", Probe(600, 60, NO, NO,
    [kH264 stringByReplacingOccurrencesOfString: @"codec_name=h264|profile=High"
                                     withString: @"codec_name=hevc|profile=Main"]
    , 20000));
  VECopyRequest *request = Request();
  request.codec = @"hevc";
  plan = PlanWith(project, request, @[ hevcA ], YES);
  PASS(plan.copiedFrames == 0 && !plan.needsParameterSetsInStream,
       "HEVC never changes its parameter sets on the way (%s)",
       [plan.reason UTF8String]);

  VEProject *little = Film();
  VEClip *clip = Add(little, @"/a.mp4", 0.0, 20.0);
  clip.opacityFadeInDuration = 15.0;
  plan = PlanWith(little, Request(), @[ ours ], NO);
  PASS(plan.copiedFrames == 0
       && [plan.reason rangeOfString: @"worth"].location != NSNotFound,
       "a film of which little could be copied is rendered whole (%s)",
       [plan.reason UTF8String]);
  PASS([[plan summary] rangeOfString: @"0 of 600"].location != NSNotFound,
       "the summary says how much is copied");
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  CheckSources();
  CheckStream();
  CheckCuts();
  CheckReasons();
  CheckPlaces();
  CheckStreams();
  [arp release];
  return 0;
}
