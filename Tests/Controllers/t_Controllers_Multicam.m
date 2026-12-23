/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Several cameras filmed the same scene (multicam). Their clips, one per
 * track, are put in step by their sound in one undoable step; a clip
 * that would have to start before the film begins loses its first
 * seconds instead. Then the film cuts between them: "cut to angle 2" at
 * the playhead shows the camera on V2 from there on and hides the
 * others, again one step to undo. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "TimelineController.h"
#import "MainWindowController+Validation.h"
#import "VETimelineView.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VECommandStack.h"
#import "VERecoveryStore.h"
#import "VETestFixtures.h"
#include <unistd.h>

static VEMediaAsset *soundAsset(VEProject *project, NSString *path)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.name = [path lastPathComponent];
  asset.mediaType = VEMediaTypeAudio;
  asset.hasAudio = YES;
  asset.durationSeconds = 6.0;
  [project addAsset: asset];
  return asset;
}

static VEClip *place(VETrack *track, VEMediaAsset *asset, double start)
{
  VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
  clip.sourceIn = 0.0;
  clip.sourceOut = 6.0;
  clip.timelineStart = start;
  [track addClip: clip];
  [clip release];
  return clip;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  NSString *storeDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-multicam-%d", (int)getpid()]];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory: storeDir];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  TimelineController *controller = document.timelineController;
  VETimeline *timeline = document.project.timeline;
  VETimelineView *view = [controller timelineView];
  MainWindowController *window = document.mainWindowController;
  PASS([window reasonAgainstAction: @selector(cutToAngle:) tag: 1] != nil
       && [window reasonAgainstAction: @selector(cutToAngle:) tag: 2] != nil,
       "an empty film has no angle to cut to");
  double frame = 1.0 / document.project.settings.fps;

  /* Camera 1 on the storyline heard the room 0.7 s into its recording,
   * camera 2 right away, camera 3 1.5 s in. */
  VEClip *camera1 = [VEClip clipWithAssetID:
    soundAsset(document.project, VETestNoiseWAV(42, 0.7)).uniqueID];
  camera1.sourceIn = 0.0;
  camera1.sourceOut = 6.0;
  [timeline appendClipsToMain: @[ camera1 ]];
  [camera1 release];
  [controller addTrackOfKind: VETrackKindOverlay];
  [controller addTrackOfKind: VETrackKindOverlay];
  NSMutableArray *overlays = [NSMutableArray array];
  for (VETrack *track in timeline.tracks)
    if (track.kind == VETrackKindOverlay)
      [overlays addObject: track];
  VEClip *camera2 = place(overlays[0],
                          soundAsset(document.project, VETestNoiseWAV(42, 0.0)),
                          3.0);
  VEClip *camera3 = place(overlays[1],
                          soundAsset(document.project, VETestNoiseWAV(42, 1.5)),
                          2.0);
  [view reloadData];

  /* --- in step by their sound --- */
  view.selectedClipIDs = @[ camera1.uniqueID, camera2.uniqueID,
                            camera3.uniqueID ];
  NSError *error = nil;
  BOOL synced = [controller synchronizeSelectedClipsByAudio: &error];
  PASS(synced, "the cameras are put in step (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  PASS(fabs(camera2.timelineStart - 0.7) < frame,
       "the camera that heard it at once starts 0.7 s later (%.3f)",
       camera2.timelineStart);
  PASS(fabs(camera3.timelineStart) < 1e-6
       && fabs(camera3.sourceIn - 0.8) < frame,
       "the one that would start before the film loses its first 0.8 s "
       "(starts %.3f, from %.3f)", camera3.timelineStart, camera3.sourceIn);
  PASS(camera1.timelineStart == 0.0, "the storyline stays where it is");
  PASS([document isDocumentEdited], "which counts as a change");

  [document.commandStack undo];
  PASS(camera2.timelineStart == 3.0 && camera3.timelineStart == 2.0
       && camera3.sourceIn == 0.0,
       "and one undo puts every camera back");
  [document.commandStack redo];

  /* Unrelated sound is refused rather than guessed at. */
  VEClip *stranger = place(overlays[0],
                           soundAsset(document.project, VETestNoiseWAV(7, 0.0)),
                           10.0);
  [view reloadData];
  view.selectedClipIDs = @[ camera1.uniqueID, stranger.uniqueID ];
  error = nil;
  PASS(![controller synchronizeSelectedClipsByAudio: &error] && error != nil
       && stranger.timelineStart == 10.0,
       "a clip that did not hear the same thing is left alone");
  view.selectedClipIDs = @[ stranger.uniqueID ];
  [controller timelineViewDidRequestDeleteSelected: view];

  /* --- cutting between the cameras --- */
  [controller setPlayheadTime: 0.0];
  [controller cutToAngle: 1];
  PASS(camera2.opacity == 0.0 && camera3.opacity == 0.0,
       "cutting to angle 1 hides the other cameras");

  [controller setPlayheadTime: 3.0];
  [controller cutToAngle: 2];
  NSArray *v2 = [overlays[0] clips];
  NSArray *v3 = [overlays[1] clips];
  PASS([v2 count] == 2 && [v2[0] opacity] == 0.0 && [v2[1] opacity] == 1.0
       && fabs([v2[1] timelineStart] - 3.0) < 1e-6,
       "angle 2 shows its camera from the playhead on (%lu parts)",
       (unsigned long)[v2 count]);
  PASS([v3 count] == 2 && [[v3 lastObject] opacity] == 0.0,
       "and keeps the third hidden");
  PASS([window reasonAgainstAction: @selector(cutToAngle:) tag: 2] != nil
       && [window reasonAgainstAction: @selector(cutToAngle:) tag: 1] == nil
       && [window reasonAgainstAction: @selector(cutToAngle:) tag: 3] == nil,
       "the angle that is shown is not offered again, the others are");

  /* A cut made before an earlier one lasts only until that one. */
  [controller setPlayheadTime: 2.0];
  [controller cutToAngle: 3];
  v2 = [overlays[0] clips];
  v3 = [overlays[1] clips];
  PASS([v3 count] == 3 && [v3[1] opacity] == 1.0
       && fabs([v3[1] timelineStart] - 2.0) < 1e-6
       && [v3[2] opacity] == 0.0,
       "angle 3 shows from 2 s until the cut at 3 s");
  PASS([v2 count] == 3 && [v2[1] opacity] == 0.0 && [v2[2] opacity] == 1.0,
       "and angle 2 still takes over at 3 s");

  [document.commandStack undo];
  PASS([[overlays[0] clips] count] == 2 && [[overlays[1] clips] count] == 2,
       "one undo takes a cut back");

  NSUInteger before = [[overlays[0] clips] count];
  [controller cutToAngle: 9];
  PASS([[overlays[0] clips] count] == before,
       "there is no angle 9 to cut to");

  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath: storeDir error: NULL];
  VETestCleanupFixtures();
  [arp release];
  return 0;
}
