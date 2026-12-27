/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What can be set for a clip, in the order people need it. Every row works
 * on the clip it is handed, never on the one it was made for, because the
 * same rows serve several clips. Blocks that need the inspector get it
 * unretained: the inspector owns the rows. */

#import "InspectorControllerPrivate.h"

#import "MainWindowController.h"
#import "TimelineController+ClipSettings.h"
#import "VEAutoMotionPreset.h"
#import "VEClip+Edits.h"
#import "VEClip+Frame.h"
#import "VEDuckingEffect.h"
#import "VEEditingCommands.h"
#import "VEKeyframes.h"
#import "VEMediaAsset.h"
#import "VEMenuChoices.h"
#import "VENumberText.h"
#import "VEProject+Clips.h"
#import "VEProjectSettings.h"
#import "VESpeedCommand.h"
#import "VETimecode.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VETransitionModel.h"

/* What the speed popup shows for a speed it does not list. */
static const double kCustomSpeed = 0.0;

@implementation InspectorController (ClipRows)

#pragma mark - What a clip is

- (VETrackKind)kindOfTrackWithClip:(VEClip *)clip
{
  return [_document.project.timeline
           trackContainingClipID: clip.uniqueID].kind;
}

- (BOOL)clipIsStill:(VEClip *)clip
{
  return clip.isTitleClip
    || [_document.project assetOfClip: clip].mediaType
         == VEMediaTypeImage;
}

/* Media that is missing from the library may well have some. */
- (BOOL)clipHasSound:(VEClip *)clip
{
  VEProject *project = _document.project;
  return [project hasSound: clip]
    || (![project isStill: clip] && [project assetOfClip: clip] == nil);
}

- (NSArray<VEInspectorSection *> *)sectionsForClip:(VEClip *)clip
{
  BOOL picture = [_document.project hasPicture: clip];
  BOOL sound = [self clipHasSound: clip];
  NSMutableArray *sections = [NSMutableArray array];
  if (clip.isTitleClip)
    [sections addObject: [self titleSection]];
  [sections addObject: [self clipSectionForClip: clip]];
  if (![self clipIsStill: clip])
    [sections addObject: [self speedSectionForClip: clip sound: sound]];
  if (picture)
    [sections addObjectsFromArray: [self pictureSectionsForClip: clip]];
  if (sound)
    [sections addObjectsFromArray: [self soundSectionsForClip: clip]];
  if (!clip.isTitleClip)
    [sections addObject: [self effectsSectionForClip: clip
                                         withPicture: picture
                                               sound: sound]];
  return sections;
}

#pragma mark - Rows of one kind

/* A number that is a property of the clip, shown multiplied by a factor. */
- (VEInspectorRow *)numberOfProperty:(NSString *)key
                               named:(NSString *)identifier
                               label:(NSString *)label
                              factor:(double)factor
                             minimum:(double)minimum
                             maximum:(double)maximum
                             neutral:(double)neutral
                              format:(NSString *)format
{
  VEInspectorRow *row = [VEInspectorRow numberWithIdentifier: identifier
                                                       label: label
                                                     minimum: minimum
                                                     maximum: maximum
                                                      format: format];
  row.defaultValue = @(neutral);
  row.value = ^id (VEClip *clip) {
    return @([[clip valueForKey: key] doubleValue] * factor);
  };
  row.change = ^(VEClip *clip, id value) {
    [clip setValue: @([value doubleValue] / factor) forKey: key];
  };
  return row;
}

/* How long a fade takes, which is never more than half of the clip. */
- (VEInspectorRow *)secondsOfProperty:(NSString *)key
                                label:(NSString *)label
                             undoName:(NSString *)undoName
                              toolTip:(NSString *)toolTip
{
  VEInspectorRow *row = [self numberOfProperty: key named: key label: label
                                        factor: 1.0 minimum: 0.0 maximum: 5.0
                                       neutral: 0.0 format: @"%.1f s"];
  row.highest = 60.0;
  row.change = ^(VEClip *clip, id value) {
    double most = [clip timelineDuration] / 2.0;
    [clip setValue: @(MIN([value doubleValue], most)) forKey: key];
  };
  row.undoName = undoName;
  row.toolTip = toolTip;
  return row;
}

- (VEInspectorRow *)checkboxOfProperty:(NSString *)key
                                 label:(NSString *)label
                               neutral:(BOOL)neutral
                               toolTip:(NSString *)toolTip
{
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: key kind: VEInspectorRowCheckbox
                                label: label];
  row.undoName = label;
  row.toolTip = toolTip;
  row.defaultValue = @(neutral);
  row.value = ^id (VEClip *clip) {
    return @([[clip valueForKey: key] boolValue]);
  };
  row.change = ^(VEClip *clip, id value) {
    [clip setValue: value forKey: key];
  };
  return row;
}

- (VEInspectorRow *)buttonNamed:(NSString *)identifier
                          label:(NSString *)label
                        toolTip:(NSString *)toolTip
                        perform:(void (^)(id sender))perform
{
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: identifier
                                 kind: VEInspectorRowButton label: label];
  row.toolTip = toolTip;
  row.perform = perform;
  return row;
}

#pragma mark - Title

- (VEInspectorSection *)titleSection
{
  __block InspectorController *inspector = self;
  VEInspectorSection *section =
    [VEInspectorSection sectionWithIdentifier: @"title" title: _(@"Title")];

  VEInspectorRow *text =
    [VEInspectorRow rowWithIdentifier: @"title.text"
                                 kind: VEInspectorRowText
                                label: _(@"Text:")];
  text.undoName = _(@"Set Title Text");
  text.toolTip = _(@"The words the title shows");
  text.value = ^id (VEClip *clip) {
    return clip.titlePayload[VETitleTextKey] ?: @"";
  };
  text.command = ^VECommand *(VEClip *clip, id value) {
    return [[[VESetTitleTextCommand alloc]
       initWithTimeline: inspector.document.project.timeline
                 clipID: clip.uniqueID
      titlePayloadMerge: @{ VETitleTextKey: value }] autorelease];
  };
  [section.rows addObject: text];

  VEInspectorRow *size =
    [VEInspectorRow numberWithIdentifier: @"title.size"
                                   label: _(@"Font Size:")
                                 minimum: 10.0 maximum: 200.0
                                  format: @"%.0f px"];
  size.highest = 1000.0;
  size.undoName = _(@"Font Size");
  size.toolTip = _(@"How large the letters are, in pixels of the finished film");
  VEClip *fresh = [VEClip titleClipWithText: @"" durationSeconds: 1.0];
  size.defaultValue = fresh.titlePayload[VETitleFontSizeKey];
  [fresh release];
  size.value = ^id (VEClip *clip) {
    return @([clip.titlePayload[VETitleFontSizeKey] doubleValue]);
  };
  size.change = ^(VEClip *clip, id value) {
    NSMutableDictionary *payload =
      [NSMutableDictionary dictionaryWithDictionary: clip.titlePayload];
    payload[VETitleFontSizeKey] = value;
    clip.titlePayload = payload;
  };
  [section.rows addObject: size];

  VEInspectorRow *edit =
    [self buttonNamed: @"title.edit" label: _(@"Edit Title...")
              toolTip: _(@"Change the font, the colors and the place of the title")
              perform: ^(id sender) {
                (void)sender;
                VEClip *clip = [[inspector shownClips] firstObject];
                [(id<VETimelineViewDelegate>)inspector.document
                    .timelineController timelineView: nil
                       didDoubleClickTitleClipWithID: clip.uniqueID];
              }];
  edit.sharable = NO;
  [section.rows addObject: edit];
  return section;
}

#pragma mark - Clip

- (VEInspectorSection *)clipSectionForClip:(VEClip *)clip
{
  __block InspectorController *inspector = self;
  VEInspectorSection *section =
    [VEInspectorSection sectionWithIdentifier: @"clip" title: _(@"Clip")];
  BOOL several = [[self shownClips] count] > 1;
  if (several)
    [section.rows addObject: [VEInspectorRow noteWithText:
      [NSString stringWithFormat: _(@"%lu clips selected"),
                (unsigned long)[[self shownClips] count]]]];
  else if (!clip.isTitleClip)
    [section.rows addObject:
      [VEInspectorRow rowWithIdentifier: @"clip.name"
                                   kind: VEInspectorRowNote
                                  label: [_document.project
        assetWithID: clip.assetID].name ?: _(@"Media not found")]];

  /* A clip in the storyline sits where the clips before it end, so only
   * clips beside the storyline can be placed by hand. */
  BOOL placeable = [self kindOfTrackWithClip: clip] != VETrackKindMain;
  VEInspectorRow *start =
    [VEInspectorRow rowWithIdentifier: @"start" kind: VEInspectorRowText
                                label: _(@"Start:")];
  start.sharable = NO;
  start.enabled = placeable;
  start.undoName = _(@"Move Clip");
  start.toolTip = placeable
    ? _(@"Where the clip begins in the film: hours, minutes, seconds and frames")
    : _(@"Where the clip begins in the film. Clips on the storyline follow each other; drag them to change their order.");
  start.value = ^id (VEClip *target) {
    return [VETimecode stringFromSeconds: target.timelineStart
                             fps: inspector.document.project.settings.fps];
  };
  start.command = ^VECommand *(VEClip *target, id value) {
    VETimeline *timeline = inspector.document.project.timeline;
    double time = [VETimecode secondsFromString: value
                             fps: inspector.document.project.settings.fps];
    if (time < 0.0)
      return nil;
    return [[[VEMoveClipCommand alloc]
      initWithTimeline: timeline
                clipID: target.uniqueID
         toTrackWithID: [timeline trackContainingClipID:
                                    target.uniqueID].uniqueID
                atTime: time] autorelease];
  };
  [section.rows addObject: start];

  VEInspectorRow *duration =
    [VEInspectorRow rowWithIdentifier: @"duration" kind: VEInspectorRowText
                                label: _(@"Duration:")];
  duration.undoName = _(@"Trim Clip");
  duration.toolTip =
    _(@"How long the clip lasts: hours, minutes, seconds and frames. Changing it moves the end of the clip.");
  duration.value = ^id (VEClip *target) {
    return [VETimecode stringFromSeconds: [target timelineDuration]
                             fps: inspector.document.project.settings.fps];
  };
  duration.command = ^VECommand *(VEClip *target, id value) {
    VEProject *project = inspector.document.project;
    double seconds = [VETimecode secondsFromString: value
                             fps: inspector.document.project.settings.fps];
    if (seconds < VEShortestClip
        || ([project isStill: target] && seconds > VELongestStill))
      return nil;
    /* Trimming one clip of several moves the next one before its turn, so
     * a fixed end would be in the wrong place by then. */
    if (several)
      return [inspector commandForClip: target named: _(@"Trim Clip") key: nil
                              mutation: ^(VEClip *trimmed) {
        [trimmed setTimelineEndTime: [project endOfClip: trimmed
                                           withDuration: seconds]];
      }];
    return [[[VETrimClipCommand alloc]
      initWithTimeline: inspector.document.project.timeline
                clipID: target.uniqueID
                  edge: VETrimEdgeRight
        toBoundaryTime: target.timelineStart + seconds] autorelease];
  };
  [section.rows addObject: duration];

  if (several)
    [self addButtonsForSeveralClipsTo: section];

  [self addTransitionRowsForClip: clip edge: VETransitionEdgeIn to: section];
  [self addTransitionRowsForClip: clip edge: VETransitionEdgeOut to: section];

  VEInspectorRow *label =
    [VEInspectorRow rowWithIdentifier: @"label" kind: VEInspectorRowPopup
                                label: _(@"Label Color:")];
  label.undoName = _(@"Label Color");
  label.toolTip =
    _(@"A color for the clip in the timeline, to group clips or to find one again. It is not part of the film.");
  label.choices = [VEMenuChoices labelColorChoices];
  id none = label.choices[0][1];
  label.defaultValue = none;
  label.value = ^id (VEClip *target) {
    return [target.colorLabelHex length] > 0
      ? [target.colorLabelHex uppercaseString] : none;
  };
  label.change = ^(VEClip *target, id value) {
    target.colorLabelHex = [value isEqual: none] ? nil : value;
  };
  [section.rows addObject: label];

  if (!clip.isTitleClip)
    {
      VEInspectorRow *replace =
        [self buttonNamed: @"replace" label: _(@"Replace Media...")
                  toolTip: _(@"Show another file in this place and keep all settings of the clip")
                  perform: ^(id sender) {
                    [inspector.document.mainWindowController
                      replaceMedia: sender];
                  }];
      replace.sharable = NO;
      [section.rows addObject: replace];
    }
  return section;
}

- (void)addButtonsForSeveralClipsTo:(VEInspectorSection *)section
{
  __block InspectorController *inspector = self;
  [section.rows addObject:
    [self buttonNamed: @"match" label: _(@"Match Duration")
              toolTip: _(@"Make all selected clips as long as the first one")
              perform: ^(id sender) {
                (void)sender;
                [inspector.document.timelineController
                  matchDurationsForSelectedClips];
              }]];
  [section.rows addObject:
    [self buttonNamed: @"set-in" label: _(@"Set In Point")
              toolTip: _(@"Let all selected clips begin at the same time of their media as the first one")
              perform: ^(id sender) {
                (void)sender;
                double point = [[[inspector shownClips] firstObject] sourceIn];
                [inspector changeClipsNamed: _(@"Set In Point")
                                   mutation: ^(VEClip *target) {
                  /* A clip that ends before the point would get no length at
                   * all; it stays as it is. */
                  if (point < target.sourceOut)
                    target.sourceIn = point;
                }];
              }]];
  [section.rows addObject:
    [self buttonNamed: @"set-out" label: _(@"Set Out Point")
              toolTip: _(@"Let all selected clips end at the same time of their media as the first one")
              perform: ^(id sender) {
                (void)sender;
                VEProject *project = inspector.document.project;
                double point = [[[inspector shownClips] firstObject] sourceOut];
                [inspector changeClipsNamed: _(@"Set Out Point")
                                   mutation: ^(VEClip *target) {
                  double media = [project mediaLengthOfClip: target];
                  if (point > target.sourceIn)
                    target.sourceOut = media > 0.0 ? MIN(point, media)
                                                   : point;
                }];
              }]];
}

/* On the storyline the boundary into a clip belongs to the clip before it,
 * so In shows that boundary's transition, wherever the model keeps it. */
- (VETransitionModel *)transitionOfClip:(VEClip *)clip
                                   edge:(VETransitionEdge)edge
{
  if (edge == VETransitionEdgeIn)
    return [_document.project.timeline transitionBeforeClip: clip];
  return clip.transitionOut;
}

- (VECommand *)commandForTransition:(NSString *)transitionID
                           duration:(double)seconds
                             ofClip:(VEClip *)clip
                               edge:(VETransitionEdge)edge
{
  return [[[VEAddTransitionCommand alloc]
    initWithTimeline: _document.project.timeline
              clipID: clip.uniqueID
                edge: edge
      transitionType: transitionID
     durationSeconds: seconds] autorelease];
}

- (void)addTransitionRowsForClip:(VEClip *)clip
                            edge:(VETransitionEdge)edge
                              to:(VEInspectorSection *)section
{
  __block InspectorController *inspector = self;
  BOOL begins = edge == VETransitionEdgeIn;
  VEInspectorRow *kind = [VEInspectorRow
    rowWithIdentifier: begins ? @"transition-in" : @"transition-out"
                 kind: VEInspectorRowPopup
                label: begins ? _(@"Transition In:") : _(@"Transition Out:")];
  kind.undoName = _(@"Add Transition");
  kind.toolTip = begins
    ? _(@"The transition from the clip before to this one, such as a dissolve or a wipe. None is a hard cut.")
    : _(@"The transition from this clip to the next one, such as a dissolve or a wipe. None is a hard cut.");
  /* A cut is the absence of a transition, so it is offered as None. */
  NSMutableArray *choices =
    [NSMutableArray arrayWithObject: @[ _(@"None"), VETransitionCut ]];
  for (NSString *transitionID in [VETransitionModel offeredTransitionIDs])
    if (![transitionID isEqualToString: VETransitionCut])
      [choices addObject:
        @[ _([VETransitionModel displayNameForTransitionID: transitionID]),
           transitionID ]];
  kind.choices = choices;
  kind.defaultValue = VETransitionCut;
  kind.value = ^id (VEClip *target) {
    return [inspector transitionOfClip: target edge: edge].transitionID
      ?: VETransitionCut;
  };
  kind.command = ^VECommand *(VEClip *target, id value) {
    VETransitionModel *now = [inspector transitionOfClip: target edge: edge];
    if (now == nil && [value isEqual: VETransitionCut])
      return nil;
    return [inspector commandForTransition: value
                                  duration: now != nil ? now.durationSeconds
                                                       : 1.0
                                    ofClip: target edge: edge];
  };
  [section.rows addObject: kind];

  if ([self transitionOfClip: clip edge: edge] == nil)
    return;
  VEInspectorRow *length = [VEInspectorRow
    numberWithIdentifier: begins ? @"transition-in.length"
                                 : @"transition-out.length"
                   label: _(@"Length:")
                 minimum: 0.1 maximum: 5.0 format: @"%.2f s"];
  length.lowest = 0.04;
  length.highest = 60.0;
  length.undoName = _(@"Transition Length");
  length.toolTip = _(@"How long the transition lasts");
  length.value = ^id (VEClip *target) {
    return @([inspector transitionOfClip: target edge: edge].durationSeconds);
  };
  length.command = ^VECommand *(VEClip *target, id value) {
    return [inspector commandForTransition:
        [inspector transitionOfClip: target edge: edge].transitionID
                                  duration: [value doubleValue]
                                    ofClip: target edge: edge];
  };
  [section.rows addObject: length];
  NSString *shortened =
    [_document.project.timeline noteOnTransitionAtEdge: edge ofClip: clip];
  if (shortened != nil)
    [section.rows addObject: [VEInspectorRow noteWithText: shortened]];
}

#pragma mark - Speed

- (VEInspectorSection *)speedSectionForClip:(VEClip *)clip sound:(BOOL)sound
{
  __block InspectorController *inspector = self;
  VEInspectorSection *section =
    [VEInspectorSection sectionWithIdentifier: @"speed" title: _(@"Speed")];

  /* The speeds an editor reaches for, so nobody has to aim a slider at
   * exactly half speed. */
  VEInspectorRow *preset =
    [VEInspectorRow rowWithIdentifier: @"speed.preset"
                                 kind: VEInspectorRowPopup
                                label: _(@"Speed:")];
  preset.undoName = _(@"Change Speed");
  preset.toolTip =
    _(@"How fast the clip plays. Below 1x is slow motion and makes the clip longer, above 1x is fast motion and makes it shorter.");
  NSArray *speeds = @[ @[ [VENumberText stringWithFormat: @"%gx", 0.25],
                          @0.25 ],
                       @[ [VENumberText stringWithFormat: @"%gx", 0.5], @0.5 ],
                       @[ _(@"Normal"), @1.0 ], @[ @"2x", @2.0 ],
                       @[ @"4x", @4.0 ], @[ @"8x", @8.0 ],
                       @[ _(@"Custom"), @(kCustomSpeed) ] ];
  preset.choices = speeds;
  preset.value = ^id (VEClip *target) {
    for (NSArray *speed in speeds)
      if (fabs([speed[1] doubleValue] - target.speed) < 1.0e-6)
        return speed[1];
    return @(kCustomSpeed);
  };
  /* The voice that was recorded with a clip goes along. */
  preset.clipsCommand = ^VECommand *(NSArray *clips, id value, NSString *key) {
    VESpeedCommand *command = [[[VESpeedCommand alloc]
      initWithProject: inspector->_document.project clips: clips
                speed: [value doubleValue] keepsPitch: nil] autorelease];
    command.coalescingKey = key;
    return command;
  };
  /* Any speed can be typed in the field below. */
  preset.intercept = ^BOOL (id value) {
    if ([value doubleValue] != kCustomSpeed)
      return NO;
    NSTextField *field = [inspector rowNamed: @"speed"].field;
    [[field window] makeFirstResponder: field];
    return YES;
  };
  [section.rows addObject: preset];

  VEInspectorRow *speed = [self numberOfProperty: @"speed" named: @"speed"
                                           label: @"" factor: 1.0
                                         minimum: VESlowestSpeed maximum: 8.0
                                         neutral: 1.0 format: @"%.2fx"];
  speed.highest = VEFastestSpeed;
  speed.logarithmic = YES;
  speed.change = nil;
  speed.clipsCommand = preset.clipsCommand;
  speed.undoName = _(@"Change Speed");
  speed.toolTip = preset.toolTip;
  [section.rows addObject: speed];

  VEInspectorRow *backwards =
    [self checkboxOfProperty: @"reversed" label: _(@"Reverse")
                     neutral: NO
                     toolTip: _(@"Plays the clip from its end to its beginning. Use it for effects, such as water that flows back.")];
  [section.rows addObject: backwards];

  /* A freeze frame holds one picture; speed and direction would do nothing
   * to it. */
  for (VEInspectorRow *row in section.rows)
    row.enabled = !clip.isFrozen;

  if (sound)
    [section.rows addObject:
      [self checkboxOfProperty: @"keepsPitch" label: _(@"Keep Pitch")
                       neutral: YES
                       toolTip: _(@"Keeps the pitch of the audio when the speed is changed, so that voices sound natural. Without it, faster also sounds higher.")]];
  return section;
}

#pragma mark - Keyframes

/* The playhead within the clip, or a negative number outside of it. */
- (double)playheadInClip:(VEClip *)clip
{
  double time = [_document.timelineController playheadTime] - clip.timelineStart;
  return time <= [clip timelineDuration] + 1.0e-6 ? time : -1.0;
}

/* Makes a number of the clip one that can change over time: with keys the
 * row shows and sets the value at the playhead. */
- (void)keyRow:(VEInspectorRow *)row track:(NSString *)track factor:(double)factor
{
  __block InspectorController *inspector = self;
  NSString *identifier = row.identifier;
  NSString *undoName = row.undoName;
  id (^constant)(id) = [[row.value copy] autorelease];
  void (^change)(id, id) = [[row.change copy] autorelease];
  id neutral = row.defaultValue;
  row.value = ^id (VEClip *clip) {
    VEKeyframes *keys = [clip valueForKey: track];
    if (keys.isEmpty)
      return constant(clip);
    double time = [inspector playheadInClip: clip];
    return @([keys valueAtTime: MAX(time, 0.0)] * factor);
  };
  row.change = nil;
  row.command = ^VECommand *(VEClip *clip, id value) {
    if ([[clip valueForKey: track] isEmpty])
      return [inspector commandForClip: clip named: undoName key: identifier
                              mutation: ^(VEClip *target) {
        change(target, value);
      }];
    double time = [inspector playheadInClip: clip];
    if (time < 0.0)
      return nil;
    return [inspector commandForClip: clip named: undoName
        key: [NSString stringWithFormat: @"%@@%.4f", identifier, time]
                            mutation: ^(VEClip *target) {
      [[target valueForKey: track] setValue: [value doubleValue] / factor
                                     atTime: time];
    }];
  };
  row.reset = ^(VEClip *clip) {
    [inspector removeKeysFrom: [clip valueForKey: track]];
    change(clip, neutral);
  };
  row.reasonAgainst = ^NSString *(VEClip *clip) {
    return [[clip valueForKey: track] isEmpty] ? nil
      : [inspector reasonAgainstKeyInClip: clip];
  };
}

/* A keyframe is set where the playhead stands, so it has to be in the clip. */
- (NSString *)reasonAgainstKeyInClip:(VEClip *)clip
{
  return [self playheadInClip: clip] >= 0.0 ? nil
    : _(@"Put the playhead inside the clip first. Keyframes are set where the playhead is.");
}

- (void)removeKeysFrom:(VEKeyframes *)keys
{
  for (NSNumber *time in [keys keyTimes])
    [keys removeValueAtTime: [time doubleValue]];
}

- (VEInspectorRow *)keyframesCheckboxForTrack:(NSString *)track
                                     property:(NSString *)property
                                        label:(NSString *)label
                                      toolTip:(NSString *)toolTip
{
  __block InspectorController *inspector = self;
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: track kind: VEInspectorRowCheckbox
                                label: label];
  row.undoName = label;
  row.toolTip = toolTip;
  row.defaultValue = @NO;
  row.value = ^id (VEClip *clip) {
    return @(![[clip valueForKey: track] isEmpty]);
  };
  row.command = ^VECommand *(VEClip *clip, id value) {
    double time = [inspector playheadInClip: clip];
    if (![value boolValue])
      return [inspector commandForClip: clip named: label key: nil
                              mutation: ^(VEClip *target) {
        [inspector removeKeysFrom: [target valueForKey: track]];
      }];
    if (time < 0.0)
      return nil;
    return [inspector commandForClip: clip named: label key: nil
                            mutation: ^(VEClip *target) {
      [[target valueForKey: track]
        setValue: [[target valueForKey: property] doubleValue] atTime: time];
    }];
  };
  row.reasonAgainst = ^NSString *(VEClip *clip) {
    return [[clip valueForKey: track] isEmpty]
      ? [inspector reasonAgainstKeyInClip: clip] : nil;
  };
  return row;
}

/* How the values travel between the keys: one choice for all of a track's
 * keys, which is what easing a move or a fade in and out needs. */
- (VEInspectorRow *)keyframeStyleRowForTracks:(NSArray<NSString *> *)tracks
                                        named:(NSString *)identifier
{
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: identifier kind: VEInspectorRowPopup
                                label: _(@"Interpolation:")];
  row.undoName = _(@"Keyframe Interpolation");
  row.toolTip =
    _(@"How the value gets from one keyframe to the next. Linear is even, Smooth starts and stops gently, Hold jumps at the next keyframe.");
  row.choices = @[ @[ _(@"Linear"), @(VEKeyframeStyleLinear) ],
                   @[ _(@"Smooth"), @(VEKeyframeStyleSmooth) ],
                   @[ _(@"Hold"), @(VEKeyframeStyleHold) ] ];
  row.defaultValue = @(VEKeyframeStyleLinear);
  row.value = ^id (VEClip *clip) {
    for (NSString *track in tracks)
      {
        VEKeyframes *keys = [clip valueForKey: track];
        if (!keys.isEmpty)
          return @([keys styleAtTime:
                     [[[keys keyTimes] firstObject] doubleValue]]);
      }
    return @(VEKeyframeStyleLinear);
  };
  row.change = ^(VEClip *clip, id value) {
    for (NSString *track in tracks)
      [[clip valueForKey: track]
        setStyleForAllKeys: (VEKeyframeStyle)[value integerValue]];
  };
  return row;
}

#pragma mark - Picture

/* A motion preset travels over a picture that fills the frame. */
- (VEInspectorRow *)conformRowForClip:(VEClip *)clip
{
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: @"conform" kind: VEInspectorRowPopup
                                label: _(@"Spatial Conform:")];
  row.undoName = _(@"Spatial Conform");
  row.toolTip =
    _(@"How a picture with other proportions than the film is shown. Fit shows all of it with black bars beside it. Fill (Crop) covers the whole frame and cuts off the rest; Position under Transform chooses what is seen. With a Motion it always fills the frame.");
  row.choices = @[ @[ _(@"Fit"), @NO ], @[ _(@"Fill (Crop)"), @YES ] ];
  row.defaultValue = @NO;
  row.enabled = clip.autoMotionPreset == VEAutoMotionPresetNone;
  row.value = ^id (VEClip *target) { return @([target coversFrame]); };
  row.change = ^(VEClip *target, id value) {
    target.fillsFrame = [value boolValue];
  };
  return row;
}

- (NSArray<VEInspectorSection *> *)pictureSectionsForClip:(VEClip *)clip
{
  VEInspectorSection *section =
    [VEInspectorSection sectionWithIdentifier: @"picture"
                                        title: _(@"Video")];
  VEInspectorRow *opacity = [self numberOfProperty: @"opacity"
    named: @"opacity" label: _(@"Opacity:") factor: 100.0
    minimum: 0.0 maximum: 100.0 neutral: 100.0 format: @"%.0f %%"];
  opacity.undoName = _(@"Set Opacity");
  opacity.toolTip =
    _(@"How opaque the video is. At 0 percent it is fully transparent and shows the track below. With keyframes, this is the value at the playhead.");
  [self keyRow: opacity track: @"opacityKeyframes" factor: 100.0];
  [section.rows addObject: opacity];

  [section.rows addObject:
    [self secondsOfProperty: @"opacityFadeInDuration"
                      label: _(@"Video Fade In:")
                   undoName: _(@"Video Fade In")
                    toolTip: _(@"How long the video takes to appear at the start of the clip, from black or from the track below. Use it for a soft beginning.")]];
  [section.rows addObject:
    [self secondsOfProperty: @"opacityFadeOutDuration"
                      label: _(@"Video Fade Out:")
                   undoName: _(@"Video Fade Out")
                    toolTip: _(@"How long the video takes to disappear at the end of the clip, to black or to the track below")]];

  if (clip.fillsFrame
      || [_document.project hasOtherShape: clip])
    [section.rows addObject: [self conformRowForClip: clip]];

  BOOL overlay = [self kindOfTrackWithClip: clip] == VETrackKindOverlay;
  if ([self clipIsStill: clip])
    {
      VEInspectorRow *motion =
        [VEInspectorRow rowWithIdentifier: @"motion" kind: VEInspectorRowPopup
                                    label: _(@"Motion:")];
      motion.undoName = _(@"Motion");
      motion.toolTip =
        _(@"Slowly pans or zooms over a still image, also known as the Ken Burns effect. Use it to bring life into photos.");
      /* A menu made here for every clip of a selection took most of the
       * time of Select All. */
      NSMutableArray<NSArray *> *choices = [NSMutableArray arrayWithArray:
        [VEMenuChoices motionPresetChoices]];
      if (clip.isTitleClip)
        for (NSUInteger i = 0; i < [choices count]; i++)
          if ([choices[i][1] integerValue] == VEAutoMotionPresetNone)
            choices[i] = @[ [VEMenuChoices ownMotionOfTitlePayload:
                               clip.titlePayload], choices[i][1] ];
      motion.choices = choices;
      motion.defaultValue = @(VEAutoMotionPresetNone);
      motion.value = ^id (VEClip *target) {
        return @(target.autoMotionPreset);
      };
      motion.change = ^(VEClip *target, id value) {
        target.autoMotionPreset = [value integerValue];
      };
      [section.rows addObject: motion];
    }
  else if (!clip.isFrozen)
    [section.rows addObject:
      [self checkboxOfProperty: @"stabilizationEnabled"
                         label: _(@"Stabilization")
                       neutral: NO
                       toolTip: _(@"Evens out the shake of a handheld camera. Use it when a shot was filmed without a tripod.")]];

  VEInspectorSection *more =
    [VEInspectorSection sectionWithIdentifier: @"picture.more"
      title: overlay ? _(@"Blend Mode and Keyframes") : _(@"Keyframes")];
  more.startsOpen = NO;
  more.parentIdentifier = section.identifier;
  if (overlay)
    [more.rows addObject: [self blendModeRow]];
  [more.rows addObject:
    [self keyframesCheckboxForTrack: @"opacityKeyframes"
                           property: @"opacity"
                              label: _(@"Opacity Keyframes")
                            toolTip: _(@"Lets the opacity change during the clip. Each change sets a keyframe at the playhead, and the value moves from one keyframe to the next.")]];
  BOOL keyed = !clip.opacityKeyframes.isEmpty;
  if (!clip.isTitleClip)
    {
      [more.rows addObject: [self placementKeyframesCheckbox]];
      keyed = keyed || [self clipMoves: clip];
    }
  if (keyed)
    [more.rows addObject:
      [self keyframeStyleRowForTracks:
              [@[ @"opacityKeyframes" ]
                arrayByAddingObjectsFromArray: [self placementTracks]]
                                named: @"picture.style"]];

  /* A title is placed in the Title Editor. */
  if (clip.isTitleClip)
    return @[ section, more ];
  return @[ section, [self placementSectionOpen: overlay forClip: clip
                                         within: section.identifier], more ];
}

#pragma mark - Size and position

- (NSArray<NSString *> *)placementTracks
{
  return @[ @"scaleKeyframes", @"positionXKeyframes", @"positionYKeyframes",
            @"rotationKeyframes" ];
}

/* A size or place that holds for the whole clip is a single key at its
 * start; any other key makes it one that changes. */
- (BOOL)isMoving:(VEKeyframes *)keys
{
  return keys.count > 1
    || (keys.count == 1
        && [[[keys keyTimes] firstObject] doubleValue] > 1.0e-6);
}

- (BOOL)clipMoves:(VEClip *)clip
{
  for (NSString *track in [self placementTracks])
    if ([self isMoving: [clip valueForKey: track]])
      return YES;
  return NO;
}

- (double)neutralValueOfPlacementTrack:(NSString *)track
{
  return [track isEqualToString: @"scaleKeyframes"] ? 1.0 : 0.0;
}

- (double)valueOfPlacementTrack:(NSString *)track ofClip:(VEClip *)clip
{
  VEKeyframes *keys = [clip valueForKey: track];
  if (keys.isEmpty)
    return [self neutralValueOfPlacementTrack: track];
  return [keys valueAtTime: MAX(0.0, [self playheadInClip: clip])];
}

- (VEInspectorRow *)placementRowForTrack:(NSString *)track
                                   label:(NSString *)label
                                  factor:(double)factor
                                 minimum:(double)minimum
                                 maximum:(double)maximum
                                  format:(NSString *)format
                                undoName:(NSString *)undoName
                                 toolTip:(NSString *)toolTip
{
  __block InspectorController *inspector = self;
  VEInspectorRow *row =
    [VEInspectorRow numberWithIdentifier: track label: label minimum: minimum
                                 maximum: maximum format: format];
  row.undoName = undoName;
  row.toolTip = toolTip;
  row.defaultValue = @([self neutralValueOfPlacementTrack: track] * factor);
  row.value = ^id (VEClip *clip) {
    return @([inspector valueOfPlacementTrack: track ofClip: clip] * factor);
  };
  row.command = ^VECommand *(VEClip *clip, id value) {
    double time = 0.0;
    if ([inspector clipMoves: clip])
      time = [inspector playheadInClip: clip];
    if (time < 0.0)
      return nil;
    return [inspector commandForClip: clip named: undoName
        key: [NSString stringWithFormat: @"%@@%.4f", track, time]
                            mutation: ^(VEClip *target) {
      [[target valueForKey: track] setValue: [value doubleValue] / factor
                                     atTime: time];
    }];
  };
  row.reset = ^(VEClip *clip) {
    [inspector removeKeysFrom: [clip valueForKey: track]];
  };
  row.reasonAgainst = ^NSString *(VEClip *clip) {
    return [inspector clipMoves: clip]
      ? [inspector reasonAgainstKeyInClip: clip] : nil;
  };
  return row;
}

- (VEInspectorSection *)placementSectionOpen:(BOOL)open
                                     forClip:(VEClip *)clip
                                      within:(NSString *)parent
{
  /* Once across the frame, or as far as there is more of a picture that
   * fills it. */
  NSSize reach = [_document.project reachOfClip: clip];
  double width = reach.width, height = reach.height;
  /* Of a clip above the storyline this is what matters most; the storyline
   * normally fills the frame. */
  VEInspectorSection *section = [VEInspectorSection
    sectionWithIdentifier: open ? @"overlay.place" : @"picture.place"
                    title: _(@"Transform")];
  section.startsOpen = open;
  section.parentIdentifier = parent;
  [section.rows addObject:
    [self placementRowForTrack: @"scaleKeyframes" label: _(@"Scale:")
      factor: 100.0 minimum: 10.0 maximum: 400.0
      format: @"%.0f %%" undoName: _(@"Scale Clip")
      toolTip: _(@"The size of the video in the frame. 100 percent fills the frame, less makes a picture in picture, more zooms in")]];
  [section.rows addObject:
    [self placementRowForTrack: @"positionXKeyframes" label: _(@"X Position:")
      factor: 1.0 minimum: -width maximum: width
      format: @"%.0f px" undoName: _(@"Move Clip")
      toolTip: _(@"How far the video is moved horizontally from the center, in pixels. Positive is right, negative is left.")]];
  [section.rows addObject:
    [self placementRowForTrack: @"positionYKeyframes" label: _(@"Y Position:")
      factor: 1.0 minimum: -height maximum: height
      format: @"%.0f px" undoName: _(@"Move Clip")
      toolTip: _(@"How far the video is moved vertically from the center, in pixels. Positive is down, negative is up.")]];
  [section.rows addObject:
    [self placementRowForTrack: @"rotationKeyframes" label: _(@"Rotation:")
      factor: 1.0 minimum: -180.0 maximum: 180.0
      format: @"%.0f\u00b0" undoName: _(@"Rotate Clip")
      toolTip: _(@"How far the video is rotated clockwise around its center. Use it to level a slanted horizon.")]];

  VEInspectorRow *turn =
    [VEInspectorRow rowWithIdentifier: @"rotationDegrees"
                                 kind: VEInspectorRowPopup
                                label: _(@"Orientation:")];
  turn.undoName = _(@"Rotate Clip");
  turn.toolTip =
    _(@"Rotates the video clockwise in quarter turns and fits it into the frame. Use it for a clip that was filmed with the camera on its side.");
  NSString *degrees = @"%.0f\u00b0";
  NSMutableArray *turns = [NSMutableArray array];
  for (NSNumber *turned in @[ @0.0, @90.0, @180.0, @270.0 ])
    [turns addObject:
      @[ [NSString stringWithFormat: degrees, [turned doubleValue]], turned ]];
  turn.choices = turns;
  turn.defaultValue = @0.0;
  turn.value = ^id (VEClip *clip) {
    double degrees = fmod(fmod(clip.rotationDegrees, 360.0) + 360.0, 360.0);
    return @(degrees);
  };
  turn.change = ^(VEClip *clip, id value) {
    clip.rotationDegrees = [value doubleValue];
  };
  [section.rows addObject: turn];
  [section.rows addObject:
    [self checkboxOfProperty: @"flipHorizontal" label: _(@"Flip Horizontally")
                     neutral: NO
                     toolTip: _(@"Mirrors the video, so that left and right are swapped")]];
  [section.rows addObject:
    [self checkboxOfProperty: @"flipVertical" label: _(@"Flip Vertically")
                     neutral: NO
                     toolTip: _(@"Mirrors the video, so that top and bottom are swapped")]];
  return section;
}

- (VEInspectorRow *)placementKeyframesCheckbox
{
  __block InspectorController *inspector = self;
  NSString *label = _(@"Transform Keyframes");
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: @"placement.keys"
                                 kind: VEInspectorRowCheckbox label: label];
  row.undoName = label;
  row.toolTip =
    _(@"Lets scale, position and rotation change during the clip. Each change sets a keyframe at the playhead, and the video moves from one keyframe to the next.");
  row.defaultValue = @NO;
  row.value = ^id (VEClip *clip) { return @([inspector clipMoves: clip]); };
  row.command = ^VECommand *(VEClip *clip, id value) {
    double time = [inspector playheadInClip: clip];
    if (time < 0.0 && [value boolValue])
      return nil;
    return [inspector commandForClip: clip named: label key: nil
                            mutation: ^(VEClip *target) {
      for (NSString *track in [inspector placementTracks])
        {
          double now = [inspector valueOfPlacementTrack: track ofClip: target];
          VEKeyframes *keys = [target valueForKey: track];
          [inspector removeKeysFrom: keys];
          if ([value boolValue])
            {
              /* The end holds the same for now, or a key at the very start
               * would be no different from no keyframes. */
              [keys setValue: now atTime: time];
              [keys setValue: now atTime: [target timelineDuration]];
            }
          else if (now != [inspector neutralValueOfPlacementTrack: track])
            [keys setValue: now atTime: 0.0];
        }
    }];
  };
  row.reasonAgainst = ^NSString *(VEClip *clip) {
    return [inspector clipMoves: clip] ? nil
      : [inspector reasonAgainstKeyInClip: clip];
  };
  return row;
}

- (VEInspectorRow *)blendModeRow
{
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: @"blend" kind: VEInspectorRowPopup
                                label: _(@"Blend Mode:")];
  row.undoName = _(@"Blend Mode");
  row.toolTip =
    _(@"How the colors of the clip are combined with the track below. Multiply darkens, Screen brightens and drops black, Overlay adds contrast.");
  row.choices = @[
    @[ _(@"Normal"), @(VEBlendModeNormal) ],
    @[ _(@"Multiply"), @(VEBlendModeMultiply) ],
    @[ _(@"Screen"), @(VEBlendModeScreen) ],
    @[ _(@"Overlay"), @(VEBlendModeOverlay) ],
    @[ _(@"Soft Light"), @(VEBlendModeSoftLight) ],
    @[ _(@"Hard Light"), @(VEBlendModeHardLight) ],
    @[ _(@"Difference"), @(VEBlendModeDifference) ],
    @[ _(@"Exclusion"), @(VEBlendModeExclusion) ]
  ];
  row.defaultValue = @(VEBlendModeNormal);
  row.value = ^id (VEClip *clip) { return @(clip.blendMode); };
  row.change = ^(VEClip *clip, id value) {
    clip.blendMode = [value integerValue];
  };
  return row;
}

#pragma mark - Sound

- (NSArray<VEInspectorSection *> *)soundSectionsForClip:(VEClip *)clip
{
  VEInspectorSection *section =
    [VEInspectorSection sectionWithIdentifier: @"sound" title: _(@"Audio")];
  [self addVoiceRowsForClip: clip to: section];
  VEInspectorRow *volume = [self numberOfProperty: @"volume" named: @"volume"
    label: _(@"Volume:") factor: 100.0 minimum: 0.0 maximum: 200.0
    neutral: 100.0 format: @"%.0f %%"];
  volume.undoName = _(@"Set Volume");
  volume.toolTip =
    _(@"How loud the clip is in the mix. 100 percent is the recorded level, 200 percent is 6 dB louder. With keyframes, this is the value at the playhead.");
  [self keyRow: volume track: @"volumeKeyframes" factor: 100.0];
  [section.rows addObject: volume];
  [section.rows addObject:
    [self checkboxOfProperty: @"muted" label: _(@"Mute") neutral: NO
                     toolTip: _(@"Silences the clip and keeps its volume setting for later")]];
  [section.rows addObject:
    [self secondsOfProperty: @"fadeInSeconds" label: _(@"Audio Fade In:")
                   undoName: _(@"Audio Fade In")
                    toolTip: _(@"How long the audio takes to rise from silence at the start of the clip. A short fade also hides a click at the cut.")]];
  [section.rows addObject:
    [self secondsOfProperty: @"fadeOutSeconds" label: _(@"Audio Fade Out:")
                   undoName: _(@"Audio Fade Out")
                    toolTip: _(@"How long the audio takes to fall to silence at the end of the clip. Use it to end music softly.")]];
  [self addDuckingRowsForClip: clip to: section];

  VEInspectorSection *more =
    [VEInspectorSection sectionWithIdentifier: @"sound.more"
                                        title: _(@"Gain and Keyframes")];
  more.startsOpen = NO;
  more.parentIdentifier = section.identifier;
  /* In decibels, like everywhere else where sound is made louder. */
  VEInspectorRow *gain =
    [VEInspectorRow numberWithIdentifier: @"gain" label: _(@"Gain:")
                                 minimum: -24.0 maximum: 12.0
                                  format: @"%.1f dB"];
  gain.lowest = -40.0;
  gain.undoName = _(@"Audio Gain");
  gain.toolTip =
    _(@"Raises or lowers the level of the recording before the volume is applied, in decibels. Use it when a recording is too quiet as a whole.");
  gain.defaultValue = @0.0;
  gain.value = ^id (VEClip *target) {
    return @(20.0 * log10(MAX(0.01, target.audioGain)));
  };
  gain.change = ^(VEClip *target, id value) {
    target.audioGain = pow(10.0, [value doubleValue] / 20.0);
  };
  [more.rows addObject: gain];
  [more.rows addObject:
    [self keyframesCheckboxForTrack: @"volumeKeyframes"
                           property: @"volume"
                              label: _(@"Volume Keyframes")
                            toolTip: _(@"Lets the volume change during the clip. Each change sets a keyframe at the playhead, and the value moves from one keyframe to the next.")]];
  if (!clip.volumeKeyframes.isEmpty)
    [more.rows addObject:
      [self keyframeStyleRowForTracks: @[ @"volumeKeyframes" ]
                                named: @"sound.style"]];
  if (clip.enhancesVoice)
    return @[ section, [self voiceStagesSectionBelow: section], more ];
  return @[ section, more ];
}

- (void)addDuckingRowsForClip:(VEClip *)clip to:(VEInspectorSection *)section
{
  VEDuckingEffect *fresh = [VEDuckingEffect duckingEffect];
  VEInspectorRow *on =
    [VEInspectorRow rowWithIdentifier: @"ducking" kind: VEInspectorRowCheckbox
                                label: _(@"Audio Ducking")];
  on.undoName = _(@"Audio Ducking");
  on.toolTip =
    _(@"Lowers the music and all other audio while this clip plays. Use it on a voice, so that it can be understood over the music.");
  on.defaultValue = @NO;
  on.value = ^id (VEClip *target) {
    return @(target.duckingEffect != nil && target.duckingEffect.isEnabled);
  };
  on.change = ^(VEClip *target, id value) {
    /* An object of its own, so that undo and redo find the old one as it
     * was. */
    VEDuckingEffect *ducking = target.duckingEffect != nil
      ? [target.duckingEffect copy] : [[VEDuckingEffect duckingEffect] copy];
    ducking.enabled = [value boolValue];
    target.duckingEffect = ducking;
    [ducking release];
  };
  [section.rows addObject: on];
  if (clip.duckingEffect == nil || !clip.duckingEffect.isEnabled)
    return;

  VEInspectorRow *reduction = [VEInspectorRow
    numberWithIdentifier: @"ducking.reduction" label: _(@"Reduction:")
                 minimum: 0.0 maximum: 100.0 format: @"%.0f %%"];
  reduction.toolTip =
    _(@"How much the other audio is lowered. 100 percent silences it");
  reduction.defaultValue = @(fresh.reduction * 100.0);
  reduction.value = ^id (VEClip *target) {
    return @(target.duckingEffect.reduction * 100.0);
  };
  reduction.change = ^(VEClip *target, id value) {
    target.duckingEffect.reduction = [value doubleValue] / 100.0;
  };
  VEInspectorRow *transition = [VEInspectorRow
    numberWithIdentifier: @"ducking.transition" label: _(@"Fade Time:")
                 minimum: 0.1 maximum: 2.0 format: @"%.1f s"];
  transition.toolTip =
    _(@"How long the other audio takes to go down and to come back up");
  transition.defaultValue = @(fresh.transitionDuration);
  transition.value = ^id (VEClip *target) {
    return @(target.duckingEffect.transitionDuration);
  };
  transition.change = ^(VEClip *target, id value) {
    target.duckingEffect.transitionDuration = [value doubleValue];
  };
  reduction.undoName = transition.undoName = _(@"Audio Ducking");
  [section.rows addObject: reduction];
  [section.rows addObject: transition];
}

@end
