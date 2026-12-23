/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController+Suggestions.h"
#import "TimelineController+Recording.h"

#import "MainWindowController.h"
#import "VEBackgroundTask.h"
#import "VEClickZoom.h"
#import "VEClip+Keystrokes.h"
#import "VEClip+Zoom.h"
#import "VEClipStateCommand.h"
#import "VECommandStack.h"
#import "VEErrorPanel.h"
#import "VEInputEvents.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VEShortenWaitingCommand.h"
#import "VESuggestionDialog.h"
#import "VETimecode.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VEWaitingFinder.h"
#import "VideoDocument.h"
#import "ViewerController.h"

#include <math.h>

static const double kFactors[] = { 1.5, 2.0, 3.0 };
static const double kQuick = 8.0;

@implementation TimelineController (Suggestions)

- (VEClip *)recordingAtPlayhead
{
  VETimeline *timeline = self.document.project.timeline;
  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  for (VEClip *clip in selected)
    if ([timeline trackContainingClipID: clip.uniqueID] == timeline.mainTrack
        && [self eventsFileOfClip: clip] != nil)
      return clip;
  double now = [self playheadTime];
  for (VEClip *clip in timeline.mainTrack.clips)
    if (clip.timelineStart <= now + 1e-6 && now <= clip.timelineEnd + 1e-6
        && [self eventsFileOfClip: clip] != nil)
      return clip;
  return nil;
}

- (NSSize)frameSize
{
  VEProjectSettings *settings = self.document.project.settings;
  return NSMakeSize(settings.width, settings.height);
}

- (void)look:(double)time
{
  [self setPlayheadTime: time];
  [self.document.viewerController showTimelineAtTime: time];
}

- (NSString *)placeText:(double)time
{
  return [VETimecode stringFromSeconds: time
                                   fps: self.document.project.settings.fps];
}

#pragma mark - Zooms

- (void)suggestZoomsToClicks
{
  VEClip *clip = [self recordingAtPlayhead];
  if (clip == nil)
    return;
  VEInputEvents *events =
    [VEInputEvents eventsWithContentsOfFile: [self eventsFileOfClip: clip]];
  double before = [self playheadTime];
  __block NSArray<VEClickZoom *> *zooms = nil;
  VESuggestionDialog *dialog = [[[VESuggestionDialog alloc]
    initWithTitle: _(@"Zoom to Clicks")
      choiceLabel: _(@"Scale:")
          choices: @[ @"150 %", @"200 %", @"300 %" ]
          toolTip: _(@"How much larger the picture gets. The larger it is, "
                     @"the less of the screen is seen around the click.")
     confirmTitle: _(@"Add Zooms")] autorelease];
  dialog.choice = 1;
  __block VESuggestionDialog *shown = dialog;
  dialog.lines = ^NSArray<NSString *> *(NSInteger choice) {
    [zooms release];
    zooms = [[VEClickZoom zoomsForClip: clip events: events
                                factor: kFactors[choice]
                             frameSize: [self frameSize]] retain];
    shown.text = [zooms count] > 0
      ? _(@"The picture is enlarged where something was clicked:")
      : _(@"There is no click without a zoom in this clip.");
    NSMutableArray *lines = [NSMutableArray array];
    for (VEClickZoom *zoom in zooms)
      [lines addObject: [NSString stringWithFormat:
        zoom.clicks == 1 ? _(@"%@   1 click") : _(@"%@   %lu clicks"),
        [self placeText: zoom.time], (unsigned long)zoom.clicks]];
    return lines;
  };
  /* The click itself, with its ring. */
  dialog.show = ^(NSUInteger line) {
    [self look: zooms[line].time + 1.0];
  };
  NSIndexSet *wanted =
    [dialog runModalForWindow: [self.document.mainWindowController window]];
  NSArray<VEClickZoom *> *chosen =
    wanted == nil ? @[] : [zooms objectsAtIndexes: wanted];
  if ([chosen count] > 0)
    [self addZooms: chosen toClip: clip];
  [self look: [chosen count] > 0
    ? [chosen firstObject].time + 0.5 : before];
  [zooms release];
}

- (void)changeClip:(VEClip *)clip named:(NSString *)name
          mutation:(void (^)(VEClip *clip))mutation
{
  [self.document.commandStack executeCommand:
    [[[VEClipStateCommand alloc]
      initWithTimeline: self.document.project.timeline
                clipID: clip.uniqueID name: name
              mutation: mutation] autorelease]];
  [self timelineView].selectedClipIDs = @[ clip.uniqueID ];
  [self refreshAfterModelChange: self];
}

- (void)addZooms:(NSArray<VEClickZoom *> *)zooms
          toClip:(VEClip *)clip
{
  NSSize frame = [self frameSize];
  [self changeClip: clip named: _(@"Zoom to Clicks")
          mutation: ^(VEClip *changed) {
    for (VEClickZoom *zoom in zooms)
      [changed zoomToArea: zoom.area atTime: zoom.time
               forSeconds: zoom.seconds frameSize: frame];
  }];
}

- (VEClip *)clipZoomedAtPlayhead
{
  double now = [self playheadTime];
  NSMutableArray<VEClip *> *clips =
    [NSMutableArray arrayWithArray: [[self timelineView] selectedClips]];
  [clips addObjectsFromArray:
    self.document.project.timeline.mainTrack.clips];
  for (VEClip *clip in clips)
    if (clip.timelineStart <= now && now <= clip.timelineEnd
        && [clip hasZoomAtTime: now])
      return clip;
  return nil;
}

- (BOOL)canRemoveZoom
{
  return [self clipZoomedAtPlayhead] != nil;
}

- (void)removeZoom
{
  VEClip *clip = [self clipZoomedAtPlayhead];
  if (clip == nil)
    return;
  double now = [self playheadTime];
  [self changeClip: clip named: _(@"Remove Zoom")
          mutation: ^(VEClip *changed) {
    [changed removeZoomAtTime: now];
  }];
  [self look: now];
}

#pragma mark - Waiting

/* The files of one recording end in the time at which it began. */
static NSString *Moment(NSString *path)
{
  NSString *name =
    [[path lastPathComponent] stringByDeletingPathExtension];
  static const NSUInteger length = 19;    // 2026-01-31 12-34-56
  return [name length] <= length ? nil
    : [[path stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:
          [name substringFromIndex: [name length] - length]];
}

- (NSArray<VEClip *> *)soundsRecordedWithClip:(VEClip *)clip
{
  VEProject *project = self.document.project;
  NSString *moment =
    Moment([[project assetWithID: clip.assetID].fileURL path]);
  NSMutableArray<VEClip *> *sounds = [NSMutableArray array];
  if (moment == nil || clip.speed != 1.0)
    return sounds;
  double begin = clip.timelineStart - clip.sourceIn;
  for (VETrack *track in project.timeline.tracks)
    if (track.kind == VETrackKindMusic)
      for (VEClip *sound in track.clips)
        if (sound.speed == 1.0
            && fabs(sound.timelineStart - sound.sourceIn - begin) < 0.1
            && sound.timelineStart < clip.timelineEnd
            && sound.timelineEnd > clip.timelineStart
            && [Moment([[project assetWithID: sound.assetID].fileURL path])
                 isEqualToString: moment])
          [sounds addObject: sound];
  return sounds;
}

/* Seconds of the recording as seconds of the film. */
- (double)timeOfSourceTime:(double)time inClip:(VEClip *)clip
{
  return clip.timelineStart + (time - clip.sourceIn) / clip.speed;
}

- (void)suggestShorterWaiting
{
  VEClip *clip = [self recordingAtPlayhead];
  if (clip == nil)
    return;
  VEProject *project = self.document.project;
  VEInputEvents *events =
    [VEInputEvents eventsWithContentsOfFile: [self eventsFileOfClip: clip]];
  NSString *picture = [[project assetWithID: clip.assetID].fileURL path];
  NSMutableArray<NSString *> *sounds = [NSMutableArray array];
  for (VEClip *sound in [self soundsRecordedWithClip: clip])
    {
      NSString *path = [[project assetWithID: sound.assetID].fileURL path];
      if (![sounds containsObject: path])
        [sounds addObject: path];
    }
  double from = clip.sourceIn, to = clip.sourceOut;
  double before = [self playheadTime];

  VESuggestionDialog *dialog = [[[VESuggestionDialog alloc]
    initWithTitle: _(@"Shorten Waiting")
      choiceLabel: _(@"What to Do:")
          choices: @[ _(@"Cut"), _(@"Speed Up 8x") ]
          toolTip: _(@"Cut takes the waiting out of the film. Speed Up lets "
                     @"it pass quickly and silently, so that one sees that "
                     @"time went by.")
     confirmTitle: _(@"Shorten")] autorelease];
  dialog.text = _(@"Looking for places where nothing happens...");
  __block NSArray<NSArray<NSNumber *> *> *found = nil;
  __block NSError *problem = nil;
  __block BOOL open = YES;
  __block VESuggestionDialog *shown = dialog;
  dialog.lines = ^NSArray<NSString *> *(NSInteger choice) {
    (void)choice;
    NSMutableArray *lines = [NSMutableArray array];
    for (NSArray<NSNumber *> *range in found)
      [lines addObject: [NSString stringWithFormat: _(@"%@   %.1f seconds"),
        [self placeText: [self timeOfSourceTime: [range[0] doubleValue]
                                         inClip: clip]],
        ([range[1] doubleValue] - [range[0] doubleValue]) / clip.speed]];
    return lines;
  };
  dialog.show = ^(NSUInteger line) {
    [self look: [self timeOfSourceTime: [found[line][0] doubleValue]
                                inClip: clip]];
  };

  void (^finish)(NSArray *, NSError *) = ^(NSArray *ranges, NSError *error) {
    if (!open)
      return;
    if (ranges == nil)
      {
        problem = [error retain];
        [shown cancel: nil];
        return;
      }
    found = [ranges retain];
    double seconds = 0.0;
    for (NSArray<NSNumber *> *range in found)
      seconds += [range[1] doubleValue] - [range[0] doubleValue];
    shown.text = [found count] == 0
      ? _(@"Something happens all the time in this clip.")
      : [NSString stringWithFormat:
          _(@"Nothing happens here, %.0f seconds in all:"),
          seconds / clip.speed];
    [shown reload];
  };
  VEBackgroundTask *task = [VEBackgroundTask taskWithWorkBlock:
    ^(VEBackgroundTask *running) {
      NSError *error = nil;
      NSArray *ranges = [VEWaitingFinder waitingInRecording: picture
        sounds: sounds events: events from: from to: to task: running
         error: &error];
      [dialog deliver: ^{ finish(ranges, error); }];
    }];
  [task retain];
  [task start];
  NSIndexSet *wanted =
    [dialog runModalForWindow: [self.document.mainWindowController window]];
  open = NO;
  [task cancel];
  [task release];
  if ([wanted count] > 0)
    [self shortenWaiting: [found objectsAtIndexes: wanted] ofClip: clip
                   speed: dialog.choice == 0 ? 0.0 : kQuick];
  else
    [self look: before];
  if (problem != nil)
    [VEErrorPanel presentError: problem];
  [found release];
  [problem release];
}

- (void)shortenWaiting:(NSArray<NSArray<NSNumber *> *> *)ranges
                ofClip:(VEClip *)clip
                 speed:(double)speed
{
  NSMutableArray<NSArray<NSNumber *> *> *places = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in ranges)
    [places addObject:
      @[ @([self timeOfSourceTime: [range[0] doubleValue] inClip: clip]),
         @([self timeOfSourceTime: [range[1] doubleValue] inClip: clip]) ]];
  NSMutableArray<NSString *> *sounds = [NSMutableArray array];
  for (VEClip *sound in [self soundsRecordedWithClip: clip])
    [sounds addObject: sound.uniqueID];
  VEShortenWaitingCommand *command = [[[VEShortenWaitingCommand alloc]
    initWithTimeline: self.document.project.timeline
              clipID: clip.uniqueID soundIDs: sounds
              ranges: places speed: speed] autorelease];
  [self.document.commandStack executeCommand: command];
  [self refreshAfterModelChange: self];
  [self look: [places[0][0] doubleValue]];
}

@end
