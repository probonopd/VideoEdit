/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController+Recording.h"

#import "VEAddRecordingCommand.h"
#import "VEClip.h"
#import "VEClip+Keystrokes.h"
#import "VEClip+Zoom.h"
#import "VEClipStateCommand.h"
#import "VECommandStack.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VEInputEvents.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VideoDocument.h"
#import "ViewerController+Area.h"

@implementation TimelineController (Recording)

- (NSString *)eventsFileOfClip:(VEClip *)clip
{
  VEMediaAsset *asset = clip.assetID == nil ? nil
    : [self.document.project assetWithID: clip.assetID];
  if (asset.fileURL == nil)
    return nil;
  NSString *path = [VEInputEvents pathForRecording: [asset.fileURL path]];
  return [[NSFileManager defaultManager] isReadableFileAtPath: path]
    ? path : nil;
}

- (NSArray<VEClip *> *)keystrokeCaptionsForClip:(VEClip *)clip
{
  return [clip keystrokeCaptionsFromEvents:
    [VEInputEvents eventsWithContentsOfFile: [self eventsFileOfClip: clip]]
                               frameHeight:
    self.document.project.settings.height];
}

- (BOOL)hasCaptionsOverClip:(VEClip *)clip
{
  for (VETrack *track in self.document.project.timeline.tracks)
    if (track.kind == VETrackKindTitles)
      for (VEClip *other in track.clips)
        if ([other isKeystrokeCaption]
            && other.timelineStart < clip.timelineEnd
            && other.timelineEnd > clip.timelineStart)
          return YES;
  return NO;
}

- (NSString *)reasonAgainstKeystrokeCaptions
{
  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  VEClip *clip = [selected firstObject];
  if ([selected count] != 1 || [self eventsFileOfClip: clip] == nil)
    return _(@"Select a screen recording that was made with VideoEdit.");
  if ([self hasCaptionsOverClip: clip])
    return _(@"There are keystroke captions over this clip already.");
  return [[self keystrokeCaptionsForClip: clip] count] > 0 ? nil
    : _(@"No shortcut was used in this part of the recording.");
}

- (void)addKeystrokeCaptionsToSelectedClip
{
  if ([self reasonAgainstKeystrokeCaptions] != nil)
    return;
  VEClip *clip = [[[self timelineView] selectedClips] firstObject];
  VEAddCaptionsCommand *command = [[[VEAddCaptionsCommand alloc]
    initWithTimeline: self.document.project.timeline
            captions: [self keystrokeCaptionsForClip: clip]] autorelease];
  [self.document.commandStack executeCommand: command];
  [self refreshAfterModelChange: self];
}

#pragma mark - Zoom

/* The selected clip when it is at the playhead, or that on the storyline. */
- (VEClip *)pictureAtPlayheadWhere:(BOOL (^)(VEClip *clip, double now))fits
{
  double now = [self playheadTime];
  for (VEClip *clip in [[self timelineView] selectedClips])
    if (fits(clip, now)
        && [self.document.project.timeline
             trackContainingClipID: clip.uniqueID].mediaType
             == VETrackMediaTypeVideo)
      return clip;
  for (VEClip *clip in self.document.project.timeline.mainTrack.clips)
    if (fits(clip, now))
      return clip;
  return nil;
}

- (VEClip *)clipToZoom
{
  return [self pictureAtPlayheadWhere: ^BOOL(VEClip *clip, double now) {
    return [clip canZoomAtTime: now];
  }];
}

- (void)chooseAreaToZoomTo
{
  if ([self clipToZoom] == nil)
    return;
  ViewerController *viewer = self.document.viewerController;
  [viewer showTimelineAtTime: [self playheadTime]];
  __block TimelineController *controller = self;
  [viewer chooseAreaWithMessage:
      _(@"Draw a rectangle around what to enlarge. Escape cancels.")
                     keepsShape: YES
                     completion: ^(NSRect area) {
    [controller zoomToArea: area];
  }];
}

- (void)zoomToArea:(NSRect)area
{
  VEClip *clip = [self clipToZoom];
  if (clip == nil)
    return;
  double now = [self playheadTime];
  VEProjectSettings *settings = self.document.project.settings;
  NSSize frame = NSMakeSize(settings.width, settings.height);
  __block double there = now;
  VEClipStateCommand *command = [[[VEClipStateCommand alloc]
    initWithTimeline: self.document.project.timeline
              clipID: clip.uniqueID
                name: _(@"Zoom to Area")
            mutation: ^(VEClip *changed) {
    there = [changed zoomToArea: area atTime: now frameSize: frame];
  }] autorelease];
  [self.document.commandStack executeCommand: command];
  /* The inspector shows the keyframes and the viewer what came of it. */
  [self timelineView].selectedClipIDs = @[ clip.uniqueID ];
  [self setPlayheadTime: there];
  [self refreshAfterModelChange: self];
  [self.document.viewerController showTimelineAtTime: there];
}

#pragma mark - Hide

- (NSSize)pictureSizeOfClip:(VEClip *)clip
{
  VEMediaAsset *asset =
    [self.document.project assetWithID: clip.assetID];
  return NSMakeSize(asset.width, asset.height);
}

- (VEClip *)clipToHideIn
{
  return [self pictureAtPlayheadWhere: ^BOOL(VEClip *clip, double now) {
    return clip.assetID != nil && now >= clip.timelineStart - 1e-6
      && now < clip.timelineEnd - 1e-6
      && [self pictureSizeOfClip: clip].width > 0.0;
  }];
}

- (void)chooseAreaToHide
{
  if ([self clipToHideIn] == nil)
    return;
  ViewerController *viewer = self.document.viewerController;
  [viewer showTimelineAtTime: [self playheadTime]];
  __block TimelineController *controller = self;
  [viewer chooseAreaWithMessage:
      _(@"Draw a rectangle around what to hide. Escape cancels.")
                     keepsShape: NO
                     completion: ^(NSRect area) {
    [controller hideArea: area];
  }];
}

- (void)hideArea:(NSRect)area
{
  VEClip *clip = [self clipToHideIn];
  if (clip == nil)
    return;
  double now = [self playheadTime];
  VEProjectSettings *settings = self.document.project.settings;
  NSRect part = [clip areaOfPictureOfSize: [self pictureSizeOfClip: clip]
                               seenInArea: area
                                   atTime: now
                                frameSize: NSMakeSize(settings.width,
                                                      settings.height)];
  if (NSIsEmptyRect(part))
    return;
  VEClipStateCommand *command = [[[VEClipStateCommand alloc]
    initWithTimeline: self.document.project.timeline
              clipID: clip.uniqueID
                name: _(@"Hide Area")
            mutation: ^(VEClip *changed) {
    VEEffect *effect = [VEEffectCatalog freshEffectWithID: @"mosaic"];
    [effect setNumber: NSMidX(part) forParameterNamed: @"center-x"];
    [effect setNumber: NSMidY(part) forParameterNamed: @"center-y"];
    [effect setNumber: MAX(0.01, NSWidth(part)) forParameterNamed: @"width"];
    [effect setNumber: MAX(0.01, NSHeight(part)) forParameterNamed: @"height"];
    [changed.effects addObject: effect];
    [effect release];
  }] autorelease];
  [self.document.commandStack executeCommand: command];
  [self timelineView].selectedClipIDs = @[ clip.uniqueID ];
  [self refreshAfterModelChange: self];
  [self.document.viewerController showTimelineAtTime: now];
}

@end
