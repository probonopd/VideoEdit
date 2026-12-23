/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController+Trimming.h"

#import "VideoDocument.h"
#import "ViewerController.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"

@implementation TimelineController (Trimming)

- (VEProject *)projectForTrimmingClip:(VEClip *)clip begins:(double *)begins
{
  VEProject *project = self.document.project;
  VEMediaAsset *asset = [project assetWithID: clip.assetID];
  if (asset.mediaType != VEMediaTypeVideo || asset.durationSeconds <= 0.0
      || clip.isFrozen
      || [project.timeline trackContainingClipID: clip.uniqueID].kind
           == VETrackKindMusic)
    return nil;

  VEClip *all = [[clip copy] autorelease];
  double media = asset.durationSeconds;
  double end = [clip latestEndWithMediaLength: media];
  *begins = [clip earliestStartWithMediaLength: media];
  [all setTimelineStartTime: *begins];
  [all setTimelineEndTime: end];
  all.timelineStart = 0.0;
  all.transitionOut = nil;
  all.fadeInSeconds = all.fadeOutSeconds = 0.0;
  all.opacityFadeInDuration = all.opacityFadeOutDuration = 0.0;

  VEProject *alone = [[[VEProject alloc] init] autorelease];
  alone.settings = project.settings;
  [alone addAsset: asset];
  [alone.timeline appendClipsToMain: @[ all ]];
  return alone;
}

- (void)timelineView:(id)view
     isTrimmingClipWithID:(NSString *)clipID
                     edge:(VETrimEdge)edge
                   toTime:(double)time
{
  (void)view;
  VideoDocument *document = self.document;
  VETimeline *timeline = document.project.timeline;
  VEClip *clip = [timeline clipWithID: clipID];
  if (clip == nil)
    return;
  if (![_trimClipID isEqualToString: clipID])
    {
      [self forgetTrimming];
      _trimClipID = [clipID copy];
      _trimProject = [[self projectForTrimmingClip: clip
                                            begins: &_trimBegins] retain];
      /* The viewer may be showing media from the library. */
      if ([document.viewerController showsAsset])
        [self syncEngineWithTimeline];
    }

  /* An end comes after its last picture. */
  double frame = 1.0 / document.project.settings.fps;
  double shown = edge == VETrimEdgeLeft ? time : time - frame;
  if (_trimProject != nil)
    {
      [document.viewerController showForNow: _trimProject
                                     atTime: MAX(0.0, shown - _trimBegins)];
      return;
    }
  /* A photo is the same everywhere, and behind it another clip begins. */
  if ([timeline trackContainingClipID: clipID] == timeline.mainTrack)
    shown = MAX(clip.timelineStart, MIN(shown, clip.timelineEnd - frame));
  [document.viewerController showForNow: nil atTime: MAX(0.0, shown)];
}

- (void)timelineViewDidEndTrimming:(id)view
{
  (void)view;
  [self forgetTrimming];
  [self.document.viewerController showAgain];
}

- (void)forgetTrimming
{
  [_trimClipID release];
  _trimClipID = nil;
  [_trimProject release];
  _trimProject = nil;
}

@end
