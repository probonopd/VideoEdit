/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Editing makes and drops model objects constantly - every undo, every
 * rebuild of the inspector, every reload of the timeline. What they own
 * has to go with them, or a long session grows without bound. The live
 * object count has to return to where it started. */

#import <Foundation/Foundation.h>
#import <Foundation/NSDebug.h>
#import "Testing.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEEffect.h"
#import "VEAudioEffect.h"
#import "VEDuckingEffect.h"
#import "VEKeyframes.h"
#import "VESpeedKeyframe.h"
#import "VESubtitle.h"
#import "VETimelineMarker.h"
#import "VETransitionModel.h"

#include <stdlib.h>
#ifdef __GLIBC__
#include <malloc.h>
#endif

/* Live instances of a class, counting only what has really been freed. */
static int liveCount(Class cls)
{
  return GSDebugAllocationCount(cls);
}

/* GNUstep 1.31.1 counts an object when its own function makes it, but the
 * compiler makes most objects without that function: they are then counted
 * only when they go, and the numbers fall for ever. Later versions count in
 * -init. Where the count is of no use, leaks show in the bytes alone. */
static BOOL CountsObjects(void)
{
  Class class = [VETrack class];
  int before = GSDebugAllocationCount(class);
  id probe = [[VETrack alloc] init];
  int with = GSDebugAllocationCount(class);
  [probe release];
  return with == before + 1 && GSDebugAllocationCount(class) == before;
}

static BOOL countsObjects = NO;

#define PASS_NO_GROWTH(cls, before, desc) \
  do { int after_ = liveCount(cls); \
       PASS(after_ <= (before), \
            "%s (%d live before, %d after)", desc, (before), after_); } while (0)

static NSArray<NSString *> *ModelClasses(void)
{
  return @[ @"VEProject", @"VEProjectSettings", @"VEProjectMetadata",
    @"VEMediaAsset", @"VETimeline", @"VETrack", @"VETimelineMarker",
    @"VESubtitle", @"VEClip", @"VEEffect", @"VEAudioEffect", @"VEKeyframes",
    @"VEKeyframeAnimation", @"VESpeedKeyframe", @"VETransitionModel",
    @"VEDuckingEffect" ];
}

/* A film that has one of everything that a file can hold. */
static VEProject *FullProject(void)
{
  VEProject *project = [[[VEProject alloc] init] autorelease];
  VEMediaAsset *asset = [[[VEMediaAsset alloc] init] autorelease];
  asset.name = @"clip.mp4";
  asset.fileURL = [NSURL fileURLWithPath: @"/tmp/clip.mp4"];
  asset.creationDate = [NSDate dateWithTimeIntervalSinceReferenceDate: 5];
  asset.metadata = @{ @"camera": @"one" };
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = 3.0;
  clip.voiceSettings = @{ @"strength": @1 };
  clip.colorLabelHex = @"#ff0000";
  VEEffect *effect = [[VEEffect effectWithID: @"blur"
                                      params: @{ @"radius": @3 }] autorelease];
  effect.filePath = @"/tmp/some.cube";
  [clip.effects addObject: effect];
  [clip.audioEffects addObject: [[VEAudioEffect
    audioEffectWithType: VEAudioEffectTypeEQ params: @{ @"gain-b": @2 }]
    autorelease]];
  for (VEKeyframes *track in [clip allKeyframeTracks])
    [track setValue: 0.5 atTime: 1.0];
  [clip.speedKeyframes addObject:
    [VESpeedKeyframe keyframeWithTime: 1.0 speed: 2.0]];
  clip.duckingEffect = [[VEDuckingEffect duckingEffect] autorelease];
  clip.transitionIn = [[VETransitionModel
    transitionWithID: [NSString stringWithFormat: @"fade-to-%@", @"black"]
     durationSeconds: 0.5] autorelease];
  clip.transitionOut = [[VETransitionModel
    transitionWithID: VETransitionFlyIn durationSeconds: 0.5] autorelease];
  VEClip *title = [[VEClip titleClipWithText: @"Hello"
                             durationSeconds: 2.0] autorelease];
  [project.timeline appendClipsToMain: @[ clip, title ]];
  [project.timeline addMarker: [[VETimelineMarker
    markerWithTime: 1.0 label: @"Here" color: nil] autorelease]];
  [project addSubtitle: [[VESubtitle subtitleWithStart: 0.0 end: 1.0
                                                  text: @"Hi"] autorelease]];
  return project;
}

/* What is made by a block goes away again; asked of every class. */
static void TestStaysLevel(const char *what, void (^work)(void))
{
  NSMutableArray<NSNumber *> *before = [NSMutableArray array];
  for (int round = 0; round < 2; round++)
    {
      for (int i = 0; i < 20; i++)
        {
          NSAutoreleasePool *pool = [NSAutoreleasePool new];
          work();
          [pool release];
        }
      if (round == 0)
        for (NSString *name in ModelClasses())
          [before addObject: @(liveCount(NSClassFromString(name)))];
    }
  NSMutableArray *grown = [NSMutableArray array];
  NSArray<NSString *> *names = ModelClasses();
  for (NSUInteger i = 0; i < [names count]; i++)
    {
      int more = liveCount(NSClassFromString(names[i])) - [before[i] intValue];
      if (more != 0)
        [grown addObject: [NSString stringWithFormat: @"%@ %+d", names[i],
                                    more]];
    }
  if (!countsObjects)
    {
      printf("%s: objects cannot be counted with this GNUstep\n", what);
      return;
    }
  PASS([grown count] == 0, "%s leaves nothing behind (%s)", what,
       [[grown componentsJoinedByString: @", "] UTF8String]);
}

/* The bytes in use, which also show strings and arrays that are left; only
 * one C library tells. */
static long BytesInUse(void)
{
#ifdef __GLIBC__
  return (long)mallinfo2().uordblks;
#else
  return 0;
#endif
}

static void TestReadingAndCopying(void)
{
  VEProject *project = [FullProject() retain];
  NSDictionary *plist = [[project plistRepresentation] retain];
  VEProject *copy = [project copy];
  PASS_EQUAL([copy plistRepresentation], plist, "a copy is the same film");
  [copy release];

  void (^reading)(void) = ^{
    [[VEProject projectWithPlist: plist] release];
  };
  void (^copying)(void) = ^{ [[project copy] release]; };
  VEClip *clip = project.timeline.mainTrack.clips[0];
  NSDictionary *state = [[clip serializedRepresentation] retain];
  void (^restoring)(void) = ^{
    [clip restoreFromSerializedRepresentation: state];
  };
  TestStaysLevel("reading a project", reading);
  TestStaysLevel("copying a project", copying);
  TestStaysLevel("restoring a clip", restoring);

  NSArray *works = @[ [[reading copy] autorelease], [[copying copy] autorelease],
                      [[restoring copy] autorelease] ];
  for (void (^work)(void) in works)
    {
      long before = 0;
      for (int i = 0; i < 400; i++)
        {
          if (i == 200)
            before = BytesInUse();
          NSAutoreleasePool *pool = [NSAutoreleasePool new];
          work();
          [pool release];
        }
      long more = BytesInUse() - before;
      PASS(more < 200 * 16, "nor does it leave bytes (%ld after 200 times)",
           more);
    }
  [state release];
  [plist release];
  [project release];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  GSDebugAllocationActive(YES);
  countsObjects = CountsObjects();
  if (!countsObjects)
    printf("This GNUstep does not count the objects the compiler makes; "
           "leaks are looked for in the bytes only.\n");

  /* Warm up, so one-off allocations do not count as growth. */
  [[[VEProject alloc] init] release];

  int projects = liveCount([VEProject class]);
  int timelines = liveCount([VETimeline class]);
  int tracks = liveCount([VETrack class]);
  int clips = liveCount([VEClip class]);
  int assets = liveCount([VEMediaAsset class]);
  int keyframes = liveCount([VEKeyframes class]);
  int effects = liveCount([VEEffect class]);

  for (int i = 0; i < 50; i++)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];

      VEProject *project = [[VEProject alloc] init];
      VEMediaAsset *asset = [[VEMediaAsset alloc] init];
      asset.name = @"clip.mp4";
      [project addAsset: asset];

      VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
      clip.sourceOut = 3.0;
      [clip.effects addObject:
        [[[VEEffect alloc] init] autorelease]];
      [clip.volumeKeyframes setValue: 0.5 atTime: 1.0];
      [project.timeline appendClipsToMain: @[ clip ]];

      VEClip *copy = [[clip copy] autorelease];
      (void)copy;

      [clip release];
      [asset release];
      [project release];
      [pool release];
    }

  PASS_NO_GROWTH([VEProject class], projects, "projects are freed");
  PASS_NO_GROWTH([VETimeline class], timelines, "timelines are freed");
  PASS_NO_GROWTH([VETrack class], tracks, "tracks are freed");
  PASS_NO_GROWTH([VEClip class], clips, "clips are freed");
  PASS_NO_GROWTH([VEMediaAsset class], assets, "assets are freed");
  PASS_NO_GROWTH([VEKeyframes class], keyframes,
                 "the keyframes of a clip go with it");
  PASS_NO_GROWTH([VEEffect class], effects,
                 "the effects of a clip go with it");

  TestReadingAndCopying();

  [arp release];
  return 0;
}
