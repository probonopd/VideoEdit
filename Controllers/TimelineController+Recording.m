/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController+Recording.h"

#import "VEAddRecordingCommand.h"
#import "VEClip.h"
#import "VEClip+Keystrokes.h"
#import "VECommandStack.h"
#import "VEInputEvents.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VideoDocument.h"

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

@end
