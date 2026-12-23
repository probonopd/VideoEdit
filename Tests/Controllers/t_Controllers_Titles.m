/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A title belongs over the film, not behind it (SPEC 15): the timeline
 * has a title track, and a new title lands there at the playhead instead
 * of being hung on to the end of the storyline, where it would make the
 * film longer and show nothing but the title. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "TimelineController.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VERecoveryStore.h"
#import "VEMediaAsset.h"
#import "TitlePanel.h"
#import "VEViewerFrameView.h"
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-titles-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  TimelineController *controller = document.timelineController;
  VETimeline *timeline = document.project.timeline;

  for (int i = 0; i < 2; i++)
    {
      VEClip *clip = [VEClip clipWithAssetID: @"asset"];
      clip.sourceOut = 5.0;
      [timeline appendClipsToMain: @[ clip ]];
      [clip release];
    }
  double filmLength = [timeline.mainTrack lastClipEnd];

  [controller setPlayheadTime: 4.0];
  VEClip *title = [VEClip titleClipWithText: @"Chapter One"
                            durationSeconds: 3.0];
  [controller titlePanelDidCreateTitleClip: title];
  [title release];

  VETrack *titleTrack = [timeline trackForKind: VETrackKindTitles];
  PASS([titleTrack.clips count] == 1,
       "the title lands on the title track");
  PASS([timeline.mainTrack.clips count] == 2,
       "and the storyline is left alone");
  VEClip *placed = [titleTrack.clips firstObject];
  PASS(fabs(placed.timelineStart - 4.0) < 1e-6,
       "at the playhead (%g)", placed.timelineStart);
  PASS(fabs([timeline.mainTrack lastClipEnd] - filmLength) < 1e-6,
       "so the film is no longer than it was");

  [document.commandStack undo];
  PASS([[timeline trackForKind: VETrackKindTitles].clips count] == 0,
       "and adding a title can be undone");
  [document.commandStack redo];

  /* --- editing a title that is already there --- */
  VEClip *onTrack = [[timeline trackForKind: VETrackKindTitles].clips
                      firstObject];
  NSDictionary *before = [[onTrack.titlePayload copy] autorelease];
  NSDictionary *after = @{ VETitleTextKey: @"Chapter Two" };
  [controller titlePanelDidUpdateTitleClip: onTrack
                               withPayload: after
                                    motion: VEAutoMotionPresetNone];
  PASS_EQUAL(onTrack.titlePayload[VETitleTextKey], @"Chapter Two",
             "a title can be given other words");
  [document.commandStack undo];
  PASS_EQUAL(onTrack.titlePayload[VETitleTextKey],
             before[VETitleTextKey],
             "and the old ones come back");

  /* --- the film below the title that is being edited --- */
  {
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-titles-%d.png", (int)getpid()]];
    NSBitmapImageRep *green = [[[NSBitmapImageRep alloc]
      initWithBitmapDataPlanes: NULL pixelsWide: 64 pixelsHigh: 36
      bitsPerSample: 8 samplesPerPixel: 3 hasAlpha: NO isPlanar: NO
      colorSpaceName: NSCalibratedRGBColorSpace bytesPerRow: 0
      bitsPerPixel: 0] autorelease];
    unsigned char *bytes = [green bitmapData];
    memset(bytes, 0, [green bytesPerRow] * 36);
    for (int y = 0; y < 36; y++)
      for (int x = 0; x < 64; x++)
        bytes[y * [green bytesPerRow] + x * 3 + 1] = 200;
    [[green representationUsingType: NSPNGFileType properties: @{}]
      writeToFile: file atomically: YES];

    VideoDocument *film = [VideoDocument new];
    VERecoveryStore *place = [[VERecoveryStore alloc] initWithDirectory:
      [file stringByAppendingPathExtension: @"d"]];
    film.recoveryStore = place;
    [place release];
    [film makeWindowControllers];
    VEMediaAsset *asset = [[VEMediaAsset alloc] init];
    asset.fileURL = [NSURL fileURLWithPath: file];
    asset.mediaType = VEMediaTypeImage;
    asset.name = @"green.png";
    [film.project addAsset: asset];
    VEClip *still = [VEClip clipWithAssetID: asset.uniqueID];
    still.sourceOut = 5.0;
    [film.project.timeline appendClipsToMain: @[ still ]];
    [still release];
    [asset release];
    VEClip *full = [VEClip titleClipWithText: @"Hidden" durationSeconds: 2.0];
    full.titlePayload = @{ VETitleTextKey: @"Hidden",
      VETitleBackgroundColorHexKey: @"#FF0000",
      VETitleBackgroundAlphaKey: @1.0 };
    [[film.project.timeline trackForKind: VETrackKindTitles] addClip: full];
    [film.timelineController refreshAfterModelChange: nil];

    [film.timelineController showTitleEditorForClipWithID: full.uniqueID];
    VEViewerFrameView *shown =
      [[TitlePanel sharedPanel] valueForKey: @"previewView"];
    NSBitmapImageRep *seen = [NSBitmapImageRep
      imageRepWithData: [shown.frameImage TIFFRepresentation]];
    NSColor *corner = [seen colorAtX: 5 y: 5];
    PASS([corner redComponent] > 0.8 && [corner greenComponent] < 0.3,
         "the editor shows the title over the film");
    NSPopUpButton *background =
      [[TitlePanel sharedPanel] valueForKey: @"backgroundPopup"];
    [background selectItemWithTitle: @"No Background"];
    [background sendAction: [background action] to: [background target]];
    seen = [NSBitmapImageRep
      imageRepWithData: [shown.frameImage TIFFRepresentation]];
    corner = [seen colorAtX: [seen pixelsWide] / 4 y: 5];
    PASS([corner greenComponent] > 0.6 && [corner redComponent] < 0.3,
         "which is the picture below it, without the old title (%.2f %.2f)",
         [corner redComponent], [corner greenComponent]);
    PASS([full.titlePayload[VETitleBackgroundColorHexKey] isEqual: @"#FF0000"],
         "and nothing is changed before Done");
    [[[TitlePanel sharedPanel] valueForKey: @"panel"] close];
    [full release];
    [film close];
    [film release];
    [[NSFileManager defaultManager] removeItemAtPath: file error: NULL];
    [[NSFileManager defaultManager] removeItemAtPath:
      [file stringByAppendingPathExtension: @"d"] error: NULL];
  }
  /* --- a second one at the same time, seen as soon as it is there --- */
  VEClip *over = [VEClip titleClipWithText: @"Anna" durationSeconds: 3.0];
  over.titlePayload = @{ VETitleTextKey: @"Anna",
                         VETitleFadeInSecondsKey: @0.5 };
  NSString *overID = [[over.uniqueID copy] autorelease];
  NSUInteger tracks = [timeline.tracks count];
  [controller setPlayheadTime: 5.0];
  [controller titlePanelDidCreateTitleClip: over];
  [over release];
  PASS([[timeline trackForKind: VETrackKindTitles].clips count] == 1
       && [timeline.tracks count] == tracks + 1
       && [timeline.tracks lastObject].kind == VETrackKindTitles
       && [timeline clipWithID: overID].timelineStart == 5.0,
       "a title over another title gets a track of its own");
  PASS(fabs([controller playheadTime] - 5.52) < 0.03,
       "the playhead goes where the title has faded in (%g)",
       [controller playheadTime]);
  PASS_EQUAL([controller timelineView].selectedClipIDs, @[ overID ],
             "and the new title is selected");
  [document.commandStack undo];
  PASS([timeline.tracks count] == tracks, "one undo takes both back");

  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-titles-%d", (int)getpid()]] error: NULL];
  [arp release];
  return 0;
}
