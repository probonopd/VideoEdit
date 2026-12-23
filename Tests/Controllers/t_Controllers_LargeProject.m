/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A long film in the real window: 300 clips and 100 titles. What happens
 * with every edit (the timeline is reloaded, the engine brought in step,
 * the inspector rebuilt, the safety copy written) is measured in processor
 * time, so that other programs at work do not count; the limits are
 * several times what is measured, so only a change of the order of
 * magnitude fails. Titles are counted: the second window draws none.
 * VE_LARGE_CLIPS and VE_LARGE_TITLES change the size (1000 and 1000 is
 * what the figures in the commit were taken with; the limits are for the
 * usual size), VE_LARGE_LOOP=<step> repeats one step for a profiler.
 * Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#include <time.h>
#import "VideoDocument.h"
#import "TimelineController.h"
#import "InspectorController.h"
#import "MediaLibraryController.h"
#import "ViewerController.h"
#import "VETimelineView.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VERecoveryStore.h"
#import "VEWaveformStore.h"
#import "VETitleCache.h"
#include "../VETestShell.h"
#include <unistd.h>

static NSString *Scratch(void)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-large-%d", (int)getpid()]];
}

static double Milliseconds(int times, void (^block)(void))
{
  clock_t start = clock();
  for (int i = 0; i < times; i++)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      block();
      [pool release];
    }
  return (double)(clock() - start) * 1000.0 / CLOCKS_PER_SEC / times;
}

/* What was deferred with a delay of zero happens here. */
static void Settle(void)
{
  for (int i = 0; i < 3; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: [NSDate date]];
}

static int Count(const char *name, int otherwise)
{
  const char *text = getenv(name);
  return text != NULL ? atoi(text) : otherwise;
}

static void Step(NSString *name, int times, double limit,
                 void (^block)(void))
{
  const char *loop = getenv("VE_LARGE_LOOP");
  if (loop != NULL && [name hasPrefix: @(loop)])
    {
      fprintf(stderr, "looping %s, pid %d\n", [name UTF8String],
              (int)getpid());
      for (;;)
        Milliseconds(1, block);
    }
  double took = Milliseconds(times, block);
  PASS(took < limit, "%s (%.1f ms)", [name UTF8String], took);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath: Scratch() withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  [VEWaveformStore setCacheBaseDirectory:
    [Scratch() stringByAppendingPathComponent: @"cache"]];

  NSString *film = [Scratch() stringByAppendingPathComponent: @"film.mp4"];
  NSString *command = [NSString stringWithFormat:
    @"ffmpeg -nostdin -loglevel error -y -f lavfi "
    @"-i testsrc=s=320x240:r=25:d=20 -f lavfi -i sine=d=20 "
    @"-c:v libx264 -g 25 -pix_fmt yuv420p -c:a aac '%@'", film];
  if (VETestShell([command UTF8String]) != 0)
    return 2;

  int clipCount = Count("VE_LARGE_CLIPS", 300);
  int titleCount = Count("VE_LARGE_TITLES", 100);

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [Scratch() stringByAppendingPathComponent: @"recovery"]];
  document.recoveryStore = store;
  [store release];

  VEProject *project = document.project;
  NSMutableArray<VEMediaAsset *> *assets = [NSMutableArray array];
  for (int i = 0; i < 20; i++)
    {
      VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
      asset.name = [NSString stringWithFormat: @"film %d.mp4", i];
      asset.fileURL = [NSURL fileURLWithPath: film];
      asset.mediaType = VEMediaTypeVideo;
      asset.durationSeconds = 20.0;
      asset.width = 320;
      asset.height = 240;
      asset.framesPerSecond = 25.0;
      asset.hasAudio = YES;
      [project addAsset: asset];
      [assets addObject: asset];
    }
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (int i = 0; i < clipCount; i++)
    {
      VEClip *clip = [[VEClip clipWithAssetID:
        assets[i % 20].uniqueID] autorelease];
      clip.sourceIn = 1.0 + (i % 7);
      clip.sourceOut = clip.sourceIn + 3.0;
      [clips addObject: clip];
    }
  [project.timeline appendClipsToMain: clips];
  VETrack *titles = [project.timeline trackForKind: VETrackKindTitles];
  for (int i = 0; i < titleCount; i++)
    {
      VEClip *title = [[VEClip titleClipWithText:
        [NSString stringWithFormat: @"Title %d", i]
                                 durationSeconds: 2.0] autorelease];
      title.timelineStart = i * 3.0;
      [titles addClip: title];
    }

  __block TimelineController *controller = nil;
  __block VETimelineView *view = nil;
  Step(@"open: the window with the film in it", 1, 30000.0, ^{
    [document makeWindowControllers];
    controller = document.timelineController;
    view = [controller timelineView];
    Settle();
    [[view window] display];
  });

  Step(@"reload: the timeline view takes a change over", 5, 50.0, ^{
    [view reloadData];
  });
  Step(@"draw: the timeline is drawn", 5, 500.0, ^{
    [view setNeedsDisplay: YES];
    [[view window] display];
  });
  Step(@"sync: the engine is brought in step", 3, 3000.0, ^{
    [controller syncEngineWithTimeline];
  });
  VEClip *middle = clips[clipCount / 2];
  __block BOOL flip = NO;
  Step(@"select: a clip is selected and the inspector shows it", 5,
       1500.0, ^{
    flip = !flip;
    view.selectedClipIDs = @[ clips[clipCount / 2 + (flip ? 1 : 0)]
                                .uniqueID ];
    [controller timelineViewDidChangeSelection: view];
    Settle();
  });
  Step(@"select 1: the view takes the selection", 5, 50.0, ^{
    flip = !flip;
    view.selectedClipIDs = @[ clips[clipCount / 2 + (flip ? 1 : 0)]
                                .uniqueID ];
  });
  Step(@"select 2: the inspector shows the clip", 5, 200.0, ^{
    flip = !flip;
    view.selectedClipIDs = @[ clips[clipCount / 2 + (flip ? 1 : 0)]
                                .uniqueID ];
    [controller timelineViewDidChangeSelection: view];
  });
  Step(@"select 3: the window is drawn", 5, 500.0, ^{
    [view setNeedsDisplay: YES];
    Settle();
  });
  Step(@"select 4: only the timeline is drawn", 5, 300.0, ^{
    [view setNeedsDisplay: YES];
    [view displayIfNeeded];
  });
  view.selectedClipIDs = @[ middle.uniqueID ];
  __block double by = 0.0;
  Step(@"edit: a trim with all that follows it", 5, 4000.0, ^{
    by = by > 0.0 ? 0.0 : 0.5;
    VETrimClipCommand *trim = [[[VETrimClipCommand alloc]
      initWithTimeline: project.timeline
                clipID: middle.uniqueID
                  edge: VETrimEdgeLeft
        toBoundaryTime: middle.timelineStart + 0.25] autorelease];
    [document.commandStack executeCommand: trim];
    [controller refreshAfterModelChange: nil];
    Settle();
  });
  Step(@"undo: one step back with all that follows it", 5, 4000.0, ^{
    [controller handleUndo: nil];
    Settle();
  });
  Step(@"refresh: what every edit ends with", 5, 4000.0, ^{
    [controller refreshAfterModelChange: nil];
    Settle();
  });
  Step(@"inspector: it is rebuilt for the clip", 5, 200.0, ^{
    [controller timelineViewDidChangeSelection: view];
  });
  Step(@"library: it hears of an edit", 5, 50.0, ^{
    [[NSNotificationCenter defaultCenter]
      postNotificationName: VECommandStackDidChangeNotification
                    object: document.commandStack];
  });
  Step(@"safety copy: the recovery record is written", 3, 500.0, ^{
    [store saveProject: project identifier: @"large" originalURL: nil
                 error: NULL];
  });
  NSURL *saved = [NSURL fileURLWithPath:
    [Scratch() stringByAppendingPathComponent: @"large.veproject"]];
  Step(@"save: the project is written", 3, 500.0, ^{
    [project writeToURL: saved error: NULL];
  });
  Step(@"read: the project is read", 3, 1000.0, ^{
    [[VEProject projectWithURL: saved error: NULL] release];
  });
  Step(@"select all: every clip is selected", 3, 1500.0, ^{
    [view selectAllClips];
    [controller timelineViewDidChangeSelection: view];
    Settle();
  });
  view.selectedClipIDs = @[];
  [controller timelineViewDidChangeSelection: view];
  Settle();
  Step(@"nothing selected: the inspector shows the project", 5, 200.0, ^{
    [controller timelineViewDidChangeSelection: view];
  });

  [document close];
  [document release];

  /* The titles were drawn for the first window. */
  VideoDocument *again = [VideoDocument new];
  again.recoveryStore = [[[VERecoveryStore alloc] initWithDirectory:
    [Scratch() stringByAppendingPathComponent: @"recovery"]] autorelease];
  VEProject *read = [VEProject projectWithURL: saved error: NULL];
  [again replaceProject: read];
  [read release];
  NSUInteger drawn = [VETitleCache keptCount];
  Step(@"open again: the film in a new window", 1, 15000.0, ^{
    [again makeWindowControllers];
    Settle();
    [[[again.timelineController timelineView] window] display];
  });
  PASS(titleCount > 0 && [VETitleCache keptCount] == drawn
       && drawn == (NSUInteger)titleCount,
       "for which no title is drawn a second time (%lu drawn in all)",
       (unsigned long)[VETitleCache keptCount]);
  [again close];
  [again release];
  [fm removeItemAtPath: Scratch() error: NULL];
  [arp release];
  return 0;
}
