/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Media is dragged from the library, or files from another application, onto
 * the timeline, the empty timeline and the picture in the viewer. New files
 * get into the library and into the film in one step. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "MediaLibraryController.h"
#import "TimelineController.h"
#import "ViewerController.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEMediaAsset.h"
#import "VEMediaBrowserView.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VETestFixtures.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VEViewerFrameView.h"
#include <unistd.h>

@interface VEMediaBrowserView (UnderTest)
- (void)writeAssets:(NSArray<VEMediaAsset *> *)assets
       toPasteboard:(NSPasteboard *)board;
@end

/* What the window system hands to a view during a drag. */
@interface FakeDrag : NSObject
@property (nonatomic, retain) NSPasteboard *draggingPasteboard;
@property (nonatomic, assign) NSPoint draggingLocation;
@property (nonatomic, assign) id draggingSource;
@end
@implementation FakeDrag
- (void)dealloc
{
  self.draggingPasteboard = nil;
  [super dealloc];
}
@end

static NSUInteger yellowPixels(NSView *view)
{
  [view display];
  [view lockFocus];
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
    initWithFocusedViewRect: [view bounds]] autorelease];
  [view unlockFocus];
  NSUInteger found = 0;
  NSInteger samples = [rep samplesPerPixel];
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    {
      unsigned char *p = [rep bitmapData] + y * [rep bytesPerRow];
      for (NSInteger x = 0; x < [rep pixelsWide]; x++, p += samples)
        if (p[0] > 240 && p[1] > 205 && p[1] < 230 && p[2] < 70)
          found++;
    }
  return found;
}

static BOOL drop(id view, NSPasteboard *board, NSPoint inView)
{
  FakeDrag *drag = [[FakeDrag new] autorelease];
  drag.draggingPasteboard = board;
  drag.draggingLocation = [view convertPoint: inView toView: nil];
  NSUInteger before = yellowPixels(view);
  if ([view draggingEntered: (id)drag] == NSDragOperationNone)
    return NO;
  [view draggingUpdated: (id)drag];
  PASS(yellowPixels(view) > before + 40, "a mark shows where it will go");
  BOOL taken = [view performDragOperation: (id)drag];
  if ([view respondsToSelector: @selector(concludeDragOperation:)])
    [view concludeDragOperation: (id)drag];
  return taken;
}

static void waitForClips(VideoDocument *document, NSUInteger count)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 30.0];
  while ([[document.project.timeline allClips] count] < count
         && [limit timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runUntilDate:
      [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

static NSView *frameView(NSView *view)
{
  if ([view isKindOfClass: [VEViewerFrameView class]])
    return view;
  for (NSView *sub in [view subviews])
    if (frameView(sub) != nil)
      return frameView(sub);
  return nil;
}

static NSPasteboard *filesBoard(NSArray *paths)
{
  NSPasteboard *board = [NSPasteboard pasteboardWithName: @"ve-test-files"];
  [board declareTypes: @[ NSFilenamesPboardType ] owner: nil];
  [board setPropertyList: paths forType: NSFilenamesPboardType];
  return board;
}

static VideoDocument *newDocument(int number)
{
  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-drop-%d-%d", (int)getpid(), number]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  return document;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = newDocument(0);
  VEProject *project = document.project;
  VETimeline *timeline = project.timeline;
  VETimelineView *view = [document.timelineController timelineView];
  VEMediaBrowserView *browser = [document.mediaLibraryController browserView];
  NSView *picture = frameView([document.viewerController view]);
  [[view window] orderFront: nil];
  NSString *ramp = VETestRampMP4(), *grey = VETestGreyMP4();
  NSString *sound = VETestLoudQuietWAV();
#define AT(time, track) NSMakePoint([view.layout xForTime: time], \
  [view.layout yForTrack: track] + 12.0)

  /* Files from another application onto the empty timeline. */
  PASS(drop(view, filesBoard(@[ ramp ]), AT(3.0, timeline.mainTrack)),
       "a file is taken on the empty timeline");
  waitForClips(document, 1);
  PASS([timeline.mainTrack.clips count] == 1 && [project.assets count] == 1,
       "it is in the film and in the library");
  [browser selectAssets: project.assets];
  PASS([[browser selectedAssets] count] == 1, "which shows it");
  [document.commandStack undo];
  PASS([[timeline allClips] count] == 0 && [project.assets count] == 0,
       "one undo takes it out of both");
  [document.commandStack redo];
  VEMediaAsset *first = project.assets[0];
  PASS([[timeline allClips] count] == 1 && first != nil, "and redo back");

  /* The same file again, and a new one before the first. */
  double length = [timeline totalDuration];
  PASS(drop(view, filesBoard(@[ grey, ramp ]), AT(0.1, timeline.mainTrack)),
       "two files are taken");
  waitForClips(document, 3);
  PASS([project.assets count] == 2, "what is in the library is not doubled");
  VEClip *front = nil;
  for (VEClip *clip in timeline.mainTrack.clips)
    if (clip.timelineStart == 0.0)
      front = clip;
  PASS(![front.assetID isEqualToString: first.uniqueID],
       "the first of them is at the beginning");

  /* Sound from the file manager under the film, where it is let go. */
  VETrack *music = [timeline trackForKind: VETrackKindMusic];
  PASS(drop(view, filesBoard(@[ sound ]), AT(2.0, music)),
       "a sound is taken");
  waitForClips(document, 4);
  music = [timeline trackForKind: VETrackKindMusic];
  PASS([music.clips count] == 1
       && fabs([music.clips[0] timelineStart] - 2.0) < 0.1,
       "it begins where it was let go");

  /* From the library. */
  NSPasteboard *board = [NSPasteboard pasteboardWithName: @"ve-test-media"];
  [board declareTypes: @[ VEMediaBrowserAssetsPasteboardType,
                          NSFilenamesPboardType ] owner: nil];
  [browser writeAssets: @[ first ] toPasteboard: board];
  length = [timeline totalDuration];
  PASS(drop(view, board, AT(length + 2.0, timeline.mainTrack)),
       "media of the library is taken on the timeline");
  PASS([[timeline allClips] count] == 5, "and is there at once");
  PASS(picture != nil && drop(picture, board, NSMakePoint(40, 90)),
       "and on the picture in the viewer");
  PASS([[timeline allClips] count] == 6, "where it is added to the film");
  PASS(drop(picture, filesBoard(@[ grey ]), NSMakePoint(40, 90)),
       "so is a file");
  waitForClips(document, 7);
  PASS([[timeline allClips] count] == 7, "which is added too");

  /* A film and its sound, picked up together, begin together. */
  PASS(drop(view, filesBoard(@[ grey, sound ]), AT(0.0, timeline.mainTrack)),
       "a film and a sound are taken together");
  waitForClips(document, 9);
  NSUInteger atStart = 0;
  for (VEClip *clip in [timeline allClips])
    if (clip.timelineStart == 0.0)
      atStart++;
  PASS(atStart == 2, "and both begin where they were let go");

  /* A folder with nothing to see or hear, and text. */
  NSPasteboard *text = [NSPasteboard pasteboardWithName: @"ve-test-text"];
  [text declareTypes: @[ NSStringPboardType ] owner: nil];
  [text setString: @"hello" forType: NSStringPboardType];
  PASS(!drop(view, text, AT(1.0, timeline.mainTrack))
       && !drop(picture, text, NSMakePoint(40, 90)), "text is not taken");

  /* The library of another project has this media, not this one. */
  VideoDocument *other = newDocument(1);
  [[[other.timelineController timelineView] window] orderFront: nil];
  VETimelineView *otherView = [other.timelineController timelineView];
  PASS(drop(otherView, board, NSMakePoint([otherView.layout xForTime: 0.0],
         [otherView.layout yForTrack: other.project.timeline.mainTrack] + 12)),
       "media goes from the library of one project to the film of another");
  waitForClips(other, 1);
  PASS([[other.project.timeline allClips] count] == 1
       && [other.project.assets count] == 1, "and into its library");

  [other close];
  [document close];
  [arp release];
  return 0;
}
