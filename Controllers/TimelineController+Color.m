/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimelineController+Color.h"

#import "TimelineController+ClipSettings.h"
#import "TimelineController+Recording.h"
#import "VEClip.h"
#import "VEClip+Zoom.h"
#import "VEClipStateCommand.h"
#import "VEColorSample.h"
#import "VECommandStack.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VEErrorPanel.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VideoDocument.h"
#import "ViewerController+Area.h"

static VEEffect *GradeOf(VEClip *clip)
{
  for (VEEffect *effect in clip.effects)
    if ([effect.effectID isEqualToString: @"grade"] && effect.enabled)
      return effect;
  return nil;
}

static void SetNumbers(VEEffect *effect, NSDictionary *numbers)
{
  for (NSString *name in numbers)
    [effect setNumber: [numbers[name] doubleValue] forParameterNamed: name];
}

@implementation TimelineController (Color)

#pragma mark - Match

- (NSArray<VEClip *> *)selectedMediaClips
{
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (VEClip *clip in [self selectedClipsWithPicture])
    if (clip.assetID != nil)
      [clips addObject: clip];
  [clips sortUsingComparator: ^NSComparisonResult(VEClip *a, VEClip *b) {
    return [@(a.timelineStart) compare: @(b.timelineStart)];
  }];
  return clips;
}

- (NSString *)reasonAgainstMatchingColor
{
  VEClip *first = [[self selectedMediaClips] firstObject];
  if (first == nil)
    return _(@"Select a video or a photo.");
  VEClip *model = [self.document.project.timeline clipBefore: first];
  if (model.assetID == nil)
    return _(@"There is no video or photo right before this clip.");
  for (VEClip *clip in [[self selectedMediaClips]
                         arrayByAddingObject: model])
    if (![[NSFileManager defaultManager] fileExistsAtPath:
            [[self.document.project assetWithID: clip.assetID].fileURL path]])
      return _(@"The file of one of the clips is missing.");
  return nil;
}

- (void)matchColorToPreviousClip
{
  if ([self reasonAgainstMatchingColor] != nil)
    return;
  VEProject *project = self.document.project;
  NSArray<VEClip *> *clips = [self selectedMediaClips];
  VEColorSample *wanted =
    [VEColorSample sampleOfClip: [project.timeline clipBefore: clips[0]]
                      inProject: project withoutGrade: NO];
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VEClip *clip in clips)
    {
      VEColorSample *now = [VEColorSample sampleOfClip: clip
                                             inProject: project
                                          withoutGrade: YES];
      if (wanted == nil || now == nil)
        {
          [VEErrorPanel presentMessage: _(@"The colors could not be matched.")
                           explanation: _(@"The picture of one of the clips "
            @"cannot be read.")
                                detail: nil];
          return;
        }
      NSDictionary *numbers = [now gradeToMatch: wanted];
      VEClipStateCommand *part = [[VEClipStateCommand alloc]
        initWithTimeline: project.timeline
                  clipID: clip.uniqueID
                    name: _(@"Match Color")
                mutation: ^(VEClip *changed) {
        for (NSUInteger i = [changed.effects count]; i-- > 0;)
          if ([changed.effects[i].effectID isEqualToString: @"grade"])
            [changed.effects removeObjectAtIndex: i];
        VEEffect *grade = [VEEffectCatalog freshEffectWithID: @"grade"];
        SetNumbers(grade, numbers);
        [changed.effects addObject: grade];
        [grade release];
      }];
      [parts addObject: part];
      [part release];
    }
  VEGroupCommand *command =
    [[VEGroupCommand alloc] initWithName: _(@"Match Color") commands: parts];
  [self.document.commandStack executeCommand: command];
  [command release];
  [self refreshAfterModelChange: self];
}

#pragma mark - White balance

- (VEClip *)clipToBalance
{
  return [self clipToHideIn];
}

- (void)chooseAreaToBalance
{
  if ([self clipToBalance] == nil)
    return;
  ViewerController *viewer = self.document.viewerController;
  [viewer showTimelineAtTime: [self playheadTime]];
  __block TimelineController *controller = self;
  [viewer chooseAreaWithMessage:
      _(@"Draw a rectangle on something white or gray. Escape cancels.")
                     keepsShape: NO
                     completion: ^(NSRect area) {
    [controller balanceWhiteWithArea: area];
  }];
}

- (void)balanceWhiteWithArea:(NSRect)area
{
  VEClip *clip = [self clipToBalance];
  if (clip == nil)
    return;
  double now = [self playheadTime];
  VEProject *project = self.document.project;
  VEMediaAsset *asset = [project assetWithID: clip.assetID];
  NSRect part =
    [clip areaOfPictureOfSize: NSMakeSize(asset.width, asset.height)
                   seenInArea: area
                       atTime: now
                    frameSize: NSMakeSize(project.settings.width,
                                          project.settings.height)];
  VEColorSample *sample = NSIsEmptyRect(part) ? nil
    : [VEColorSample sampleOfClip: clip inProject: project
                            times: @[ @(now - clip.timelineStart) ]
                             area: part
                     withoutGrade: NO];
  NSDictionary *gains =
    [sample gainsToNeutralFromGrade: GradeOf(clip).params ?: @{}];
  if (gains == nil)
    {
      [VEErrorPanel presentMessage:
          _(@"The white balance cannot be set with this place.")
                       explanation: _(@"It is too dark, too bright or outside "
        @"of the picture. Choose something white or gray that is not "
        @"overexposed, such as paper, a wall or a shirt.")
                            detail: nil];
      return;
    }
  VEClipStateCommand *command = [[[VEClipStateCommand alloc]
    initWithTimeline: project.timeline
              clipID: clip.uniqueID
                name: _(@"White Balance")
            mutation: ^(VEClip *changed) {
    VEEffect *grade = GradeOf(changed);
    if (grade == nil)
      {
        grade = [[VEEffectCatalog freshEffectWithID: @"grade"] autorelease];
        [changed.effects addObject: grade];
      }
    SetNumbers(grade, gains);
  }] autorelease];
  [self.document.commandStack executeCommand: command];
  [self timelineView].selectedClipIDs = @[ clip.uniqueID ];
  [self refreshAfterModelChange: self];
  [self.document.viewerController showTimelineAtTime: now];
}

@end
