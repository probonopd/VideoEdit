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
#import "VEEditingCommands.h"
#import "VEErrorPanel.h"
#import "VEInputEvents.h"
#import "VEMediaAsset.h"
#import "VENumberText.h"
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

- (NSArray<VEClip *> *)recordingsMeant
{
  VETimeline *timeline = self.document.project.timeline;
  NSArray<VEClip *> *selected = [[self timelineView] selectedClips];
  double now = [self playheadTime];
  NSMutableArray<VEClip *> *recordings = [NSMutableArray array];
  VEClip *here = nil;
  for (VEClip *clip in timeline.mainTrack.clips)
    {
      if ([self eventsFileOfClip: clip] == nil)
        continue;
      if ([selected indexOfObjectIdenticalTo: clip] != NSNotFound)
        [recordings addObject: clip];
      if (clip.timelineStart <= now + 1e-6 && now <= clip.timelineEnd + 1e-6)
        here = clip;
    }
  if ([recordings count] == 0 && here != nil)
    [recordings addObject: here];
  [recordings sortUsingComparator: ^NSComparisonResult(VEClip *a, VEClip *b) {
    return [@(a.timelineStart) compare: @(b.timelineStart)];
  }];
  return recordings;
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
  NSArray<VEClip *> *clips = [self recordingsMeant];
  if ([clips count] == 0)
    return;
  double before = [self playheadTime];
  __block NSMutableArray<VEClickZoom *> *zooms = nil;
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
    zooms = [NSMutableArray new];
    for (VEClip *clip in clips)
      [zooms addObjectsFromArray:
        [VEClickZoom zoomsForClip: clip
                           events: [VEInputEvents eventsWithContentsOfFile:
                                     [self eventsFileOfClip: clip]]
                           factor: kFactors[choice]
                        frameSize: [self frameSize]]];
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
    [self addZooms: chosen toClips: clips];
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
         toClips:(NSArray<VEClip *> *)clips
{
  NSSize frame = [self frameSize];
  NSMutableArray<VECommand *> *commands = [NSMutableArray array];
  for (VEClip *clip in clips)
    {
      NSMutableArray<VEClickZoom *> *own = [NSMutableArray array];
      for (VEClickZoom *zoom in zooms)
        if (zoom.time >= clip.timelineStart && zoom.time < clip.timelineEnd)
          [own addObject: zoom];
      if ([own count] == 0)
        continue;
      [commands addObject: [[[VEClipStateCommand alloc]
        initWithTimeline: self.document.project.timeline
                  clipID: clip.uniqueID name: _(@"Zoom to Clicks")
                mutation: ^(VEClip *changed) {
          for (VEClickZoom *zoom in own)
            [changed zoomToArea: zoom.area atTime: zoom.time
                     forSeconds: zoom.seconds frameSize: frame];
        }] autorelease]];
    }
  [self.document.commandStack executeCommand:
    [[[VEGroupCommand alloc] initWithName: _(@"Zoom to Clicks")
                                 commands: commands] autorelease]];
  [self timelineView].selectedClipIDs = [clips valueForKey: @"uniqueID"];
  [self refreshAfterModelChange: self];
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

- (double)filmTimeOf:(NSNumber *)time inPlace:(NSArray *)place
{
  return [self timeOfSourceTime: [time doubleValue] inClip: place[0]];
}

- (void)suggestShorterWaiting
{
  /* What passes quickly already is not waiting any more. */
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (VEClip *clip in [self recordingsMeant])
    if (clip.speed < kQuick)
      [clips addObject: clip];
  if ([clips count] == 0)
    return;
  VEProject *project = self.document.project;
  double before = [self playheadTime];
  /* All that the thread needs, because the clips are not for it. */
  NSMutableArray<NSArray *> *jobs = [NSMutableArray array];
  for (VEClip *clip in clips)
    {
      NSMutableArray<NSString *> *sounds = [NSMutableArray array];
      for (VEClip *sound in [self soundsRecordedWithClip: clip])
        {
          NSString *path = [[project assetWithID: sound.assetID].fileURL path];
          if (![sounds containsObject: path])
            [sounds addObject: path];
        }
      [jobs addObject: @[
        [[project assetWithID: clip.assetID].fileURL path], sounds,
        [VEInputEvents eventsWithContentsOfFile:
                         [self eventsFileOfClip: clip]],
        @(clip.sourceIn), @(clip.sourceOut) ]];
    }

  VESuggestionDialog *dialog = [[[VESuggestionDialog alloc]
    initWithTitle: _(@"Shorten Waiting")
      choiceLabel: _(@"What to Do:")
          choices: @[ _(@"Cut"), _(@"Speed Up 8x") ]
          toolTip: _(@"Cut takes the waiting out of the film. Speed Up lets "
                     @"it pass quickly and silently, so that one sees that "
                     @"time went by.")
     confirmTitle: _(@"Shorten")] autorelease];
  dialog.text = _(@"Looking for places where nothing happens...");
  /* The clip, and begin and end in the seconds of its recording. */
  __block NSMutableArray<NSArray *> *found = nil;
  __block NSError *problem = nil;
  __block BOOL open = YES;
  __block VESuggestionDialog *shown = dialog;
  dialog.lines = ^NSArray<NSString *> *(NSInteger choice) {
    (void)choice;
    NSMutableArray *lines = [NSMutableArray array];
    for (NSArray *place in found)
      {
        double begin = [self filmTimeOf: place[1] inPlace: place];
        double end = [self filmTimeOf: place[2] inPlace: place];
        [lines addObject:
          [VENumberText stringWithFormat: _(@"%@   %.1f seconds"),
                    [self placeText: begin], end - begin]];
      }
    return lines;
  };
  dialog.show = ^(NSUInteger line) {
    [self look: [self filmTimeOf: found[line][1] inPlace: found[line]]];
  };

  void (^finish)(NSArray *, NSError *) = ^(NSArray *results, NSError *error) {
    if (!open)
      return;
    if (results == nil)
      {
        problem = [error retain];
        [shown cancel: nil];
        return;
      }
    found = [NSMutableArray new];
    double seconds = 0.0;
    for (NSUInteger i = 0; i < [results count]; i++)
      for (NSArray<NSNumber *> *range in results[i])
        {
          NSArray *place = @[ clips[i], range[0], range[1] ];
          [found addObject: place];
          seconds += [self filmTimeOf: range[1] inPlace: place]
            - [self filmTimeOf: range[0] inPlace: place];
        }
    shown.text = [found count] == 0
      ? _(@"Something happens all the time in this clip.")
      : [NSString stringWithFormat:
          _(@"Nothing happens here, %.0f seconds in all:"), seconds];
    [shown reload];
  };
  VEBackgroundTask *task = [VEBackgroundTask taskWithWorkBlock:
    ^(VEBackgroundTask *running) {
      NSError *error = nil;
      NSMutableArray *results = [NSMutableArray array];
      for (NSArray *job in jobs)
        {
          NSArray *ranges = [VEWaitingFinder waitingInRecording: job[0]
            sounds: job[1] events: job[2] from: [job[3] doubleValue]
                to: [job[4] doubleValue] task: running error: &error];
          if (ranges == nil)
            {
              results = nil;
              break;
            }
          [results addObject: ranges];
        }
      [dialog deliver: ^{ finish(results, error); }];
    }];
  [task retain];
  [task start];
  NSIndexSet *wanted =
    [dialog runModalForWindow: [self.document.mainWindowController window]];
  open = NO;
  [task cancel];
  [task release];
  if ([wanted count] > 0)
    [self shortenWaiting: [found objectsAtIndexes: wanted]
                   speed: dialog.choice == 0 ? 0.0 : kQuick];
  else
    [self look: before];
  if (problem != nil)
    [VEErrorPanel presentError: problem];
  [found release];
  [problem release];
}

- (void)shortenWaiting:(NSArray<NSArray *> *)places speed:(double)speed
{
  VETimeline *timeline = self.document.project.timeline;
  double first = [self filmTimeOf: places[0][1] inPlace: places[0]];
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (NSArray *place in places)
    if ([clips indexOfObjectIdenticalTo: place[0]] == NSNotFound)
      [clips addObject: place[0]];
  NSMutableArray<VEClip *> *others =
    [NSMutableArray arrayWithArray: timeline.mainTrack.clips];
  [others removeObjectsInArray: [self recordingsMeant]];

  /* From the end of the film, so that the times before it stay. */
  NSMutableArray<VECommand *> *commands = [NSMutableArray array];
  for (VEClip *clip in [clips reverseObjectEnumerator])
    {
      NSMutableArray<NSArray<NSNumber *> *> *ranges = [NSMutableArray array];
      for (NSArray *place in places)
        if (place[0] == clip)
          [ranges addObject: @[ @([self filmTimeOf: place[1] inPlace: place]),
                                @([self filmTimeOf: place[2] inPlace: place])
                             ]];
      [commands addObject: [[[VEShortenWaitingCommand alloc]
        initWithTimeline: timeline clipID: clip.uniqueID
                soundIDs: [[self soundsRecordedWithClip: clip]
                            valueForKey: @"uniqueID"]
                  ranges: ranges speed: speed] autorelease]];
    }
  VECommand *command = [commands count] == 1 ? commands[0]
    : [[[VEGroupCommand alloc] initWithName: [commands[0] name]
                                   commands: commands] autorelease];
  [self.document.commandStack executeCommand: command];

  /* What is left of the recordings, for the next step. */
  NSMutableArray<VEClip *> *left =
    [NSMutableArray arrayWithArray: timeline.mainTrack.clips];
  [left removeObjectsInArray: others];
  [self timelineView].selectedClipIDs = [left valueForKey: @"uniqueID"];
  [self refreshAfterModelChange: self];
  [self look: first];
}

@end
