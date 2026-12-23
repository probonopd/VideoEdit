/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Matching the color of two shots and the white balance, from the menu to
 * the measured picture, with undo. The wall is gray in one shot and lies in
 * the orange light of a lamp in the other. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#include <math.h>
#import "Testing.h"
#import "MainWindowController+Clips.h"
#import "MainWindowController+Validation.h"
#import "TimelineController+Color.h"
#import "VEClip.h"
#import "VEClipMenu.h"
#import "VEColorSample.h"
#import "VECommandStack.h"
#import "VEEffect.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VideoDocument.h"
#include <unistd.h>

static VideoDocument *document;
static NSString *directory;

static NSString *addShot(NSString *name, NSString *wall, NSString *door)
{
  NSString *path = [directory stringByAppendingPathComponent: name];
  if (wall != nil)
    system([[NSString stringWithFormat: @"ffmpeg -nostdin -v error -y "
      @"-f lavfi -i 'color=c=%@:s=320x180:r=25:d=2,drawbox=x=0:y=0:w=120"
      @":h=180:c=%@:t=fill' -c:v libx264 -qp 0 '%@'", wall, door, path]
      UTF8String]);
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.mediaType = VEMediaTypeVideo;
  asset.durationSeconds = 2.0;
  asset.width = 320;
  asset.height = 180;
  [document.project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = 2.0;
  [document.project.timeline appendClipsToMain: @[ clip ]];
  return clip.uniqueID;
}

/* The mean color of the wall in a clip as the film shows it. */
static void wallOf(NSString *clipID, double *rgb)
{
  VEClip *clip = [document.project.timeline clipWithID: clipID];
  VEColorSample *sample =
    [VEColorSample sampleOfClip: clip inProject: document.project
                          times: @[ @1.0 ]
                           area: NSMakeRect(0.6, 0.2, 0.3, 0.6)
                   withoutGrade: NO];
  for (int c = 0; c < 3; c++)
    rgb[c] = [sample meanOfChannel: c];
}

static double apart(const double *a, const double *b)
{
  return MAX(fabs(a[0] - b[0]), MAX(fabs(a[1] - b[1]), fabs(a[2] - b[2])));
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  directory = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-color-%d", getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: directory
                            withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  document = [VideoDocument new];
  document.recoveryStore = [[[VERecoveryStore alloc] initWithDirectory:
    [directory stringByAppendingPathComponent: @"Recovery"]] autorelease];
  [document makeWindowControllers];
  NSString *good = addShot(@"good.mp4", @"0xb4b4b4", @"0x303030");
  NSString *lamp = addShot(@"lamp.mp4", @"0x906c40", @"0x281c10");
  NSString *gone = addShot(@"gone.mp4", nil, nil);
  VETimeline *timeline = document.project.timeline;
  VECommandStack *stack = document.commandStack;
  MainWindowController *window = document.mainWindowController;
  TimelineController *controller = document.timelineController;
  VETimelineView *view = [controller timelineView];
  [view reloadData];
#define CLIP(id) [timeline clipWithID: id]
  SEL match = @selector(matchColor:);

  view.selectedClipIDs = @[];
  PASS([window reasonAgainstAction: match tag: 0] != nil,
       "without a clip there is nothing to match");
  view.selectedClipIDs = @[ good ];
  PASS([window reasonAgainstAction: match tag: 0] != nil,
       "nor with the first, which has no clip before it");
  view.selectedClipIDs = @[ gone ];
  PASS([window reasonAgainstAction: match tag: 0] != nil,
       "nor with one whose file is missing");
  view.selectedClipIDs = @[ lamp ];
  PASS([window reasonAgainstAction: match tag: 0] == nil,
       "the second can take the colors of the first");

  double wanted[3], before[3], now[3];
  wallOf(good, wanted);
  wallOf(lamp, before);
  id untouched = [[CLIP(lamp) serializedRepresentation] retain];
  for (int time = 0; time < 2; time++)
    {
      [window matchColor: nil];
      wallOf(lamp, now);
      PASS([CLIP(lamp).effects count] == 1 && apart(wanted, before) > 0.2
           && apart(wanted, now) < 0.03,
           "its wall gets the color of the other (%.2f %.2f %.2f)",
           now[0], now[1], now[2]);
    }
  [stack undo];
  [stack undo];
  PASS_EQUAL([CLIP(lamp) serializedRepresentation], untouched,
             "undo takes each match back in one step");
  [stack redo];
  wallOf(lamp, now);
  PASS(apart(wanted, now) < 0.03, "and redo repeats it");
  [stack undo];

  /* The selected clip is meant, wherever the playhead is. */
  [controller setPlayheadTime: 0.5];
  view.selectedClipIDs = @[ lamp ];
  PASS([window reasonAgainstAction: @selector(setWhiteBalance:) tag: 0] == nil,
       "a clip can get the white balance");
  [controller balanceWhiteWithArea: NSMakeRect(0.6, 0.3, 0.2, 0.3)];
  wallOf(lamp, now);
  PASS(before[0] - before[2] > 0.2 && fabs(now[0] - now[2]) < 0.02
       && fabs(now[0] - now[1]) < 0.02,
       "the wall is gray (%.2f %.2f %.2f)", now[0], now[1], now[2]);
  [stack undo];
  PASS_EQUAL([CLIP(lamp) serializedRepresentation], untouched,
             "undo takes it back in one step");
  [untouched release];

  [document close];
  [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
  [document release];
  [arp release];
  return 0;
}
