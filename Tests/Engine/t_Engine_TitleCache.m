/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A title is drawn once: the next engine for the same film (after the
 * project was closed and opened, for an export, for the sound) finds its
 * picture, and shows the same. What is counted is the drawing, not the
 * time.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Engine/VETitleCache.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "../../Workers/VEWaveformStore.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"
#include <unistd.h>

enum { W = 320, H = 180 };

static VEProject *film(NSArray<NSString *> *texts)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = W;
  project.settings.height = H;
  double at = 0.0;
  for (NSString *text in texts)
    {
      VEClip *clip = [[VEClip titleClipWithText: text
                                durationSeconds: 2.0] autorelease];
      clip.titlePayload = @{ VETitleTextKey: text, VETitleFontSizeKey: @30,
                             VETitleColorHexKey: @"#FFFFFF",
                             VETitleBackgroundColorHexKey: @"#000060" };
      clip.timelineStart = at;
      at += 2.0;
      [[project.timeline trackForKind: VETrackKindTitles] addClip: clip];
    }
  return project;
}

static VEMLTEngine *engineFor(VEProject *project)
{
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
  return engine;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-titlecache-%d", (int)getpid()]];
  [VEWaveformStore setCacheBaseDirectory: base];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *titles = [base stringByAppendingPathComponent: @"Titles"];

  VEProject *project = film(@[ @"HHHH", @"IIII", @"HHHH\nHHHH" ]);
  NSData *first, *second;
  {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    VEMLTEngine *engine = engineFor(project);
    PASS([VETitleCache keptCount] == 3 && [VETitleCache foundCount] == 0,
         "three titles are drawn for the first engine (%lu drawn, %lu found)",
         (unsigned long)[VETitleCache keptCount],
         (unsigned long)[VETitleCache foundCount]);
    first = [VETestEnginePicture(engine, 1.0, W, H) retain];
    second = [VETestEnginePicture(engine, 5.0, W, H) retain];
    PASS([first length] == W * H * 3 && ![first isEqualToData: second],
         "and shown");
    /* An edit that leaves the titles alone. */
    [engine synchronizeWithProject: project error: NULL];
    PASS([VETitleCache keptCount] == 3 && [VETitleCache foundCount] == 0,
         "an engine asks for a title it has only once");
    [pool release];
  }
  PASS([[fm contentsOfDirectoryAtPath: titles error: NULL] count] == 3,
       "the pictures outlive the engine and its own files (%lu)",
       (unsigned long)[[fm contentsOfDirectoryAtPath: titles error: NULL]
                        count]);

  {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    VEMLTEngine *engine = engineFor(film(@[ @"HHHH", @"IIII",
                                            @"HHHH\nHHHH" ]));
    PASS([VETitleCache keptCount] == 3 && [VETitleCache foundCount] == 3,
         "the next engine draws none (%lu drawn, %lu found)",
         (unsigned long)[VETitleCache keptCount],
         (unsigned long)[VETitleCache foundCount]);
    PASS([VETestEnginePicture(engine, 1.0, W, H) isEqualToData: first]
         && [VETestEnginePicture(engine, 5.0, W, H) isEqualToData: second],
         "and shows the same pictures, byte for byte");
    [pool release];
  }

  {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    VEProject *other = film(@[ @"HHHH", @"IIII", @"HHHH\nHHHH" ]);
    VEClip *changed = [[other.timeline trackForKind: VETrackKindTitles]
                        .clips firstObject];
    NSMutableDictionary *payload = [[changed.titlePayload mutableCopy]
                                     autorelease];
    payload[VETitleFontSizeKey] = @40;
    changed.titlePayload = payload;
    VEMLTEngine *engine = engineFor(other);
    PASS([VETitleCache keptCount] == 4 && [VETitleCache foundCount] == 5,
         "a title that looks different is drawn (%lu drawn, %lu found)",
         (unsigned long)[VETitleCache keptCount],
         (unsigned long)[VETitleCache foundCount]);
    PASS(![VETestEnginePicture(engine, 1.0, W, H) isEqualToData: first],
         "and shows as it is now");

    /* For a frame of another size nothing fits. */
    other.settings.width = W * 2;
    other.settings.height = H * 2;
    [engine synchronizeWithProject: other error: NULL];
    PASS([VETitleCache keptCount] == 7,
         "titles for a frame of another size are drawn too (%lu)",
         (unsigned long)[VETitleCache keptCount]);
    [pool release];
  }

  /* A picture that is not whole is not used. */
  for (NSString *name in [fm contentsOfDirectoryAtPath: titles error: NULL])
    [[NSData data] writeToFile:
      [titles stringByAppendingPathComponent: name] atomically: YES];
  {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSUInteger found = [VETitleCache foundCount];
    VEMLTEngine *engine = engineFor(film(@[ @"HHHH" ]));
    PASS([VETitleCache foundCount] == found
         && [VETestEnginePicture(engine, 1.0, W, H) isEqualToData: first],
         "an empty file in the cache is drawn over");
    [pool release];
  }

  /* The folder does not grow without end. */
  [VETitleCache setLimit: 1];
  {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSMutableArray *texts = [NSMutableArray array];
    for (int i = 0; i < 40; i++)
      [texts addObject: [NSString stringWithFormat: @"H%d", i]];
    engineFor(film(texts));
    NSUInteger left = [[fm contentsOfDirectoryAtPath: titles error: NULL]
                        count];
    PASS(left < 40, "over its limit the oldest pictures go (%lu left)",
         (unsigned long)left);
    [pool release];
  }

  [fm removeItemAtPath: base error: NULL];
  [first release];
  [second release];
  [arp release];
  return 0;
}
