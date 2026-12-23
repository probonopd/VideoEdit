/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

#import <AppKit/AppKit.h>

#import "VEAddSoundCommand.h"
#import "VEAgentSupport.h"
#import "VEAssetCommands.h"
#import "VEClip+Edits.h"
#import "VEClip+Titles.h"
#import "VEEditingCommands.h"
#import "VEFilmEdits.h"
#import "VEProject.h"
#import "VESubtitle.h"
#import "VETitleTemplate.h"

static const double kSame = 1e-6;

@implementation VEAgentEditor (Titles)

#pragma mark - Titles

+ (NSArray<NSString *> *)titleStyles
{
  NSMutableArray<NSString *> *styles = [NSMutableArray array];
  for (VETitleTemplate *style in [VETitleTemplate allTemplates])
    [styles addObject: style.templateID];
  return styles;
}

/* The font by its own name or that of its family, for a title that is drawn
 * in what was asked for. */
+ (NSString *)fontNamed:(NSString *)name error:(NSError **)error
{
  NSFontManager *manager = [NSFontManager sharedFontManager];
  if ([[manager availableFonts] containsObject: name])
    return name;
  NSArray<NSString *> *families = [[manager availableFontFamilies]
    sortedArrayUsingSelector: @selector(compare:)];
  if ([families containsObject: name])
    {
      NSFont *font = [manager fontWithFamily: name traits: 0 weight: 5
                                        size: 12.0];
      if (font != nil)
        return [font fontName];
    }
  NSArray *some = [families count] <= 12 ? families
    : [families subarrayWithRange: NSMakeRange(0, 12)];
  VERefuse(@"This font is not installed. There %@ %@%@.",
           [families count] == 1 ? @"is" : @"are",
           [some componentsJoinedByString: @", "],
           [some count] < [families count] ? @" and others" : @"");
}

+ (NSArray<VEAgentParameter *> *)lookParameters
{
  return @[
    VEParameter(@"font", VEAgentText,
                @"The name of an installed font or font family."),
    [VEParameter(@"size", VEAgentNumber, @"The size of the font.")
      from: 4.0 to: 2000.0 unit: @"pixels of the video frame"],
    VEParameter(@"color", VEAgentColor, @"The color of the text."),
    [VEParameter(@"background", VEAgentChoice, @"What is behind the text: "
                 @"nothing, a color all over the frame, or a plate with round "
                 @"corners.") choices: @[ @"none", @"frame", @"plate" ]],
    VEParameter(@"backgroundColor", VEAgentColor,
                @"The color of the background."),
    [VEParameter(@"backgroundOpacity", VEAgentNumber,
                 @"How opaque the background is: 1 hides the film behind it.")
      from: 0.0 to: 1.0 unit: nil],
    [VEParameter(@"alignment", VEAgentChoice, @"How lines are aligned.")
      choices: @[ @"left", @"center", @"right" ]],
    [VEParameter(@"x", VEAgentNumber, @"Where the middle of the text is, from "
                 @"the left (0) to the right (1) of the frame.")
      from: 0.0 to: 1.0 unit: nil],
    [VEParameter(@"y", VEAgentNumber, @"Where the middle of the text is, from "
                 @"the top (0) to the bottom (1) of the frame.")
      from: 0.0 to: 1.0 unit: nil],
    [VEParameter(@"fadeIn", VEAgentNumber, @"How long the title takes to "
                 @"come.") from: 0.0 to: 3.0 unit: @"seconds"],
    [VEParameter(@"fadeOut", VEAgentNumber, @"How long the title takes to "
                 @"go.") from: 0.0 to: 3.0 unit: @"seconds"] ];
}

/* What was said about the look, for -changeTitle:. The payload is the one
 * that it changes. */
+ (NSDictionary *)changesForStep:(VEAgentStep *)step
                         payload:(NSDictionary *)payload
                           error:(NSError **)error
{
  NSMutableDictionary *changes = [NSMutableDictionary dictionary];
  if ([step has: @"text"])
    changes[VETitleTextKey] = [step string: @"text"];
  if ([step has: @"font"])
    {
      NSString *font = [self fontNamed: [step string: @"font"] error: error];
      if (font == nil)
        return nil;
      changes[VETitleFontNameKey] = font;
    }
  NSDictionary *numbers = @{ @"size": VETitleFontSizeKey,
                             @"x": VETitlePositionXKey,
                             @"y": VETitlePositionYKey,
                             @"fadeIn": VETitleFadeInSecondsKey,
                             @"fadeOut": VETitleFadeOutSecondsKey };
  for (NSString *name in numbers)
    if ([step has: name])
      changes[numbers[name]] = @([step number: name]);
  if ([step has: @"color"])
    changes[VETitleColorHexKey] = [step string: @"color"];
  if ([step has: @"alignment"])
    changes[VETitleAlignmentKey] = [step string: @"alignment"];

  NSString *background = [step string: @"background"];
  BOOL has = background != nil ? ![background isEqualToString: @"none"]
    : payload[VETitleBackgroundColorHexKey] != nil;
  BOOL said = [step has: @"backgroundColor"] || [step has: @"backgroundOpacity"];
  if (said && !has)
    VERefuse(@"The title has no background. Say \"background\": \"plate\" or "
             @"\"frame\" along with its color.");
  if (background != nil && !has)
    {
      changes[VETitleBackgroundColorHexKey] = [NSNull null];
      changes[VETitleBackgroundAlphaKey] = [NSNull null];
      changes[VETitlePlateKey] = [NSNull null];
    }
  else if (background != nil)
    {
      changes[VETitlePlateKey] = [background isEqualToString: @"plate"]
        ? @YES : [NSNull null];
      if (payload[VETitleBackgroundColorHexKey] == nil)
        {
          changes[VETitleBackgroundColorHexKey] = @"#000000";
          changes[VETitleBackgroundAlphaKey] = @1.0;
        }
    }
  if ([step has: @"backgroundColor"])
    changes[VETitleBackgroundColorHexKey] = [step string: @"backgroundColor"];
  if ([step has: @"backgroundOpacity"])
    changes[VETitleBackgroundAlphaKey] =
      @([step number: @"backgroundOpacity"]);
  return changes;
}

+ (BOOL)checkText:(NSString *)name ofStep:(VEAgentStep *)step
            error:(NSError **)error
{
  if ([step has: name] && [[[step string: name] stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0)
    VERefuse(@"\"%@\" is empty. A title without words cannot be seen.", name);
  return YES;
}

+ (VECommand *)addTitleForStep:(VEAgentStep *)step error:(NSError **)error
{
  if (![self checkText: @"text" ofStep: step error: error])
    return nil;
  VETimeline *timeline = step.timeline;
  double seconds = [step number: @"seconds"];
  VEClip *title = [VEClip titleWithText: @"" seconds: seconds
    style: [VETitleTemplate templateWithID: [step string: @"style"]]
    frameHeight: step.frameSize.height];
  NSDictionary *changes = [self changesForStep: step
    payload: title.titlePayload error: error];
  if (changes == nil)
    return nil;
  [title changeTitle: changes];

  VETrack *track = nil;
  if ([step has: @"track"])
    {
      track = [step track: @"track" error: error];
      if (track == nil)
        return nil;
      if (track.kind == VETrackKindMusic)
        VERefuse(@"%@ takes sound. Titles go on a title track such as T1, or "
                 @"on V1, the storyline.", [timeline nameForTrack: track]);
    }
  double at = [step number: @"at"];
  step.clipsMade = @[ title.uniqueID ];
  step.afterwards = ^BOOL(NSError **problem) {
    VEClip *added = [timeline clipWithID: title.uniqueID];
    step.text = [NSString stringWithFormat:
      @"Adds a title for %@ on %@ at %@.", VESeconds(seconds),
      [timeline nameForTrack:
        [timeline trackContainingClipID: added.uniqueID]],
      VESeconds(added.timelineStart)];
    return [step checkRoomOfClips: @[ added ] error: problem];
  };
  if (track != nil && track == timeline.mainTrack)
    {
      double end = [track lastClipEnd];
      if (at > end + kSame)
        VERefuse(@"The storyline ends at %@ and has no gaps, so nothing can "
                 @"be added to it at %@.", VESeconds(end), VESeconds(at));
      return [VEFilmEdits commandToInsertClips: @[ title ] atTime: at
        inProject: step.project name: _(@"Add Title") error: error];
    }
  if (track != nil)
    return [[[VEAddClipsCommand alloc] initWithTimeline: timeline
      clips: @[ title ] onTrackWithID: track.uniqueID atTime: at]
      autorelease];
  VEAddSoundCommand *add = [[[VEAddSoundCommand alloc]
    initWithTimeline: timeline clips: @[ title ] preferredTrackID: nil
              atTime: at name: _(@"Add Title")] autorelease];
  add.trackKind = VETrackKindTitles;
  return add;
}

+ (VECommand *)editTitleForStep:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![self checkText: @"text" ofStep: step error: error])
    return nil;
  for (VEClip *clip in clips)
    if (!clip.isTitleClip)
      VERefuse(@"%@ is not a title.", [step placeOfClip: clip]);
  VETitleTemplate *style = ![step has: @"style"] ? nil
    : [VETitleTemplate templateWithID: [step string: @"style"]];
  double height = step.frameSize.height;
  NSMutableDictionary<NSString *, NSDictionary *> *all =
    [NSMutableDictionary dictionary];
  for (VEClip *clip in clips)
    {
      VEClip *shown = [[clip copy] autorelease];
      if (style != nil)
        [shown takeStyle: style frameHeight: height];
      NSDictionary *changes = [self changesForStep: step
        payload: shown.titlePayload error: error];
      if (changes == nil)
        return nil;
      if ([changes count] == 0 && style == nil)
        VERefuse(@"Say what changes: \"text\", \"style\" or something of the "
                 @"look.");
      all[clip.uniqueID] = changes;
    }
  [step sayOfClips: clips one: @"gets another text or look."
              many: @"get another text or look."];
  return [step changeClips: clips name: _(@"Edit Title")
                  mutation: ^(VEClip *clip) {
    if (style != nil)
      [clip takeStyle: style frameHeight: height];
    [clip changeTitle: all[clip.uniqueID]];
  }];
}

#pragma mark - Markers

/* A moment that is in the film, for what would be lost behind its end. */
+ (BOOL)checkTime:(double)time ofStep:(VEAgentStep *)step
            error:(NSError **)error
{
  double end = [step.timeline totalDuration];
  if (time > end + kSame)
    VERefuse(@"The film ends at %@, before %@.", VESeconds(end),
             VESeconds(time));
  return YES;
}

+ (VECommand *)addMarkerForStep:(VEAgentStep *)step error:(NSError **)error
{
  double at = [step number: @"at"];
  if (![self checkTime: at ofStep: step error: error])
    return nil;
  VEAddMarkerCommand *add = [[[VEAddMarkerCommand alloc]
    initWithTimeline: step.timeline time: at label: [step string: @"name"]]
    autorelease];
  step.text = [NSString stringWithFormat: @"Adds a marker at %@%@.",
    VESeconds(at), [[step string: @"name"] length] > 0
      ? @" with a name, which makes it a chapter" : @""];
  step.afterwards = ^BOOL(NSError **problem) {
    (void)problem;
    step.markersMade = @[ [add markerID] ];
    return YES;
  };
  return add;
}

+ (VECommand *)changeMarkerForStep:(VEAgentStep *)step error:(NSError **)error
{
  VETimelineMarker *marker =
    [[step markers: @"marker" error: error] firstObject];
  if (marker == nil)
    return nil;
  if (![step has: @"at"] && ![step has: @"name"])
    VERefuse(@"Say what changes: \"at\", \"name\" or both.");
  double at = [step number: @"at"];
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  NSMutableArray<NSString *> *how = [NSMutableArray array];
  if ([step has: @"at"])
    {
      if (![self checkTime: at ofStep: step error: error])
        return nil;
      [parts addObject: [[[VEMoveMarkerCommand alloc]
        initWithTimeline: step.timeline markerID: marker.uniqueID toTime: at]
        autorelease]];
      [how addObject: [@"moves to " stringByAppendingString: VESeconds(at)]];
    }
  if ([step has: @"name"])
    {
      [parts addObject: [[[VERenameMarkerCommand alloc]
        initWithTimeline: step.timeline markerID: marker.uniqueID
                   label: [step string: @"name"]] autorelease]];
      [how addObject: [[step string: @"name"] length] > 0
        ? @"gets another name" : @"loses its name and is no chapter any more"];
    }
  step.text = [NSString stringWithFormat: @"The marker at %@ %@.",
    VESeconds(marker.time), [how componentsJoinedByString: @" and "]];
  return [[[VEGroupCommand alloc] initWithName: _(@"Change Marker")
                                      commands: parts] autorelease];
}

+ (VECommand *)removeMarkersForStep:(VEAgentStep *)step
                              error:(NSError **)error
{
  NSArray<VETimelineMarker *> *markers =
    [step markers: @"markers" error: error];
  if (markers == nil)
    return nil;
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VETimelineMarker *marker in markers)
    [parts addObject: [[[VERemoveMarkerCommand alloc]
      initWithTimeline: step.timeline markerID: marker.uniqueID] autorelease]];
  step.text = [NSString stringWithFormat: @"Removes %@.",
                        VECount([markers count], @"marker")];
  return [[[VEGroupCommand alloc] initWithName: _(@"Remove Marker")
                                      commands: parts] autorelease];
}

#pragma mark - Subtitles

+ (NSArray<VESubtitle *> *)newSubtitlesForStep:(VEAgentStep *)step
{
  NSMutableArray<VESubtitle *> *subtitles = [NSMutableArray array];
  for (NSDictionary *record in [step list: @"subtitles"])
    [subtitles addObject: [VESubtitle
      subtitleWithStart: [record[@"start"] doubleValue]
                    end: [record[@"end"] doubleValue]
                   text: record[@"text"]]];
  return subtitles;
}

/* The command for a new set, if it can be shown: each with words, in the
 * film, and one at a time. */
+ (VECommand *)commandForSubtitles:(NSArray<VESubtitle *> *)subtitles
                              step:(VEAgentStep *)step error:(NSError **)error
{
  NSArray<VESubtitle *> *sorted = [subtitles sortedArrayUsingDescriptors:
    @[ [[[NSSortDescriptor alloc] initWithKey: @"startTime" ascending: YES]
         autorelease] ]];
  VESubtitle *last = nil;
  for (VESubtitle *subtitle in sorted)
    {
      if ([[subtitle.text stringByTrimmingCharactersInSet: [NSCharacterSet
            whitespaceAndNewlineCharacterSet]] length] == 0)
        VERefuse(@"The subtitle at %@ has no words.",
                 VESeconds(subtitle.startTime));
      if (subtitle.endTime <= subtitle.startTime)
        VERefuse(@"The subtitle at %@ ends at %@, before it begins.",
                 VESeconds(subtitle.startTime), VESeconds(subtitle.endTime));
      if (last != nil && subtitle.startTime < last.endTime - kSame)
        VERefuse(@"Only one subtitle can be shown at a time: one lasts from "
                 @"%@ to %@ and another one from %@ to %@.",
                 VESeconds(last.startTime), VESeconds(last.endTime),
                 VESeconds(subtitle.startTime), VESeconds(subtitle.endTime));
      last = subtitle;
    }
  if (last != nil && ![self checkTime: last.endTime ofStep: step error: error])
    return nil;
  return [[[VESetSubtitlesCommand alloc] initWithProject: step.project
    subtitles: sorted name: _(@"Change Subtitles")] autorelease];
}

+ (VECommand *)addSubtitlesForStep:(VEAgentStep *)step replacing:(BOOL)replaces
                             error:(NSError **)error
{
  NSArray<VESubtitle *> *new = [self newSubtitlesForStep: step];
  if (!replaces && [new count] == 0)
    VERefuse(@"\"subtitles\" is empty.");
  NSArray<VESubtitle *> *old = step.project.subtitles;
  step.subtitlesMade = [new valueForKey: @"uniqueID"];
  step.text = !replaces
    ? [NSString stringWithFormat: @"Adds %@.",
                VECount([new count], @"subtitle")]
    : [NSString stringWithFormat: @"Replaces %@ by %@.",
                VECount([old count], @"subtitle"),
                VECount([new count], @"subtitle")];
  return [self commandForSubtitles:
    replaces ? new : [old arrayByAddingObjectsFromArray: new]
                              step: step error: error];
}

+ (VECommand *)changeSubtitleForStep:(VEAgentStep *)step
                               error:(NSError **)error
{
  VESubtitle *old = [[step subtitles: @"subtitle" error: error] firstObject];
  if (old == nil)
    return nil;
  if (![step has: @"start"] && ![step has: @"end"] && ![step has: @"text"])
    VERefuse(@"Say what changes: \"start\", \"end\" or \"text\".");
  VESubtitle *changed = [[old copy] autorelease];
  if ([step has: @"start"])
    changed.startTime = [step number: @"start"];
  if ([step has: @"end"])
    changed.endTime = [step number: @"end"];
  if ([step has: @"text"])
    changed.text = [step string: @"text"];
  NSMutableArray *all =
    [NSMutableArray arrayWithArray: step.project.subtitles];
  all[[all indexOfObjectIdenticalTo: old]] = changed;
  step.text = [NSString stringWithFormat:
    @"The subtitle at %@ is shown from %@ to %@%@.", VESeconds(old.startTime),
    VESeconds(changed.startTime), VESeconds(changed.endTime),
    [step has: @"text"] ? @" with another text" : @""];
  return [self commandForSubtitles: all step: step error: error];
}

+ (VECommand *)removeSubtitlesForStep:(VEAgentStep *)step
                                error:(NSError **)error
{
  NSArray<VESubtitle *> *gone = [step subtitles: @"subtitles" error: error];
  if (gone == nil)
    return nil;
  NSMutableArray *all =
    [NSMutableArray arrayWithArray: step.project.subtitles];
  for (VESubtitle *subtitle in gone)
    [all removeObjectIdenticalTo: subtitle];
  step.text = [NSString stringWithFormat: @"Removes %@.",
                        VECount([gone count], @"subtitle")];
  return [self commandForSubtitles: all step: step error: error];
}

#pragma mark - The table

+ (NSArray<VEAgentOperation *> *)titleOperations
{
  NSArray<NSString *> *styles = [self titleStyles];
  NSArray<VEAgentParameter *> *(^texts)(void) = ^{
    return @[
      [VEParameter(@"start", VEAgentMoment, @"When it comes up.") needed],
      [VEParameter(@"end", VEAgentMoment, @"When it goes away.") needed],
      [VEParameter(@"text", VEAgentText, @"What it says; \\n for a new "
                   @"line.") needed] ];
  };
  return @[
    VEMakingOperation(@"addTitle", @"Puts a title over the film, on a free "
      @"title track, or on a track that is named: on V1 it stands for itself "
      @"between the clips.", [@[
        [VEParameter(@"text", VEAgentText, @"The words; \\n for a new line.")
          needed],
        [VEParameter(@"at", VEAgentMoment, @"When it begins.") needed],
        [[VEParameter(@"seconds", VEAgentNumber, @"How long it is shown.")
          from: VEShortestClip to: VELongestStill unit: @"seconds"]
          otherwise: @5],
        [[VEParameter(@"style", VEAgentChoice, @"The title style; the "
                      @"parameters below change something of it.")
          choices: styles] otherwise: @"centered-title"],
        VEParameter(@"track", VEAgentTrack, @"The track, such as \"T1\".") ]
        arrayByAddingObjectsFromArray: [self lookParameters]],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self addTitleForStep: step error: error];
      }),
    VEOperation(@"editTitle", @"Changes the words or the look of titles. "
      @"How long they are shown is changed with trimClip and when with "
      @"moveClips.", [@[
        [VEParameter(@"clips", VEAgentClips, @"The titles.") needed],
        VEParameter(@"text", VEAgentText,
                    @"The new words; \\n for a new line."),
        [VEParameter(@"style", VEAgentChoice, @"Another title style. It sets "
                     @"all of the look, before what else is said here.")
          choices: styles] ]
        arrayByAddingObjectsFromArray: [self lookParameters]],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self editTitleForStep: step error: error];
      }),
    VEMakingOperation(@"addMarker", @"Puts a marker into the film. One with a "
      @"name is a chapter of the exported film.", @[
        [VEParameter(@"at", VEAgentMoment, @"Where.") needed],
        [VEParameter(@"name", VEAgentText, @"Its name, for a chapter.")
          otherwise: @""] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self addMarkerForStep: step error: error];
      }),
    VEOperation(@"changeMarker", @"Moves a marker or gives it another name.",
      @[
        [VEParameter(@"marker", VEAgentMarker, @"The marker.") needed],
        VEParameter(@"at", VEAgentMoment, @"Its new place."),
        VEParameter(@"name", VEAgentText, @"Its new name; an empty one for a "
                    @"marker that is no chapter.") ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self changeMarkerForStep: step error: error];
      }),
    VEOperation(@"removeMarkers", @"Takes markers away.", @[
        [VEParameter(@"markers", VEAgentMarkers, @"The markers.") needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self removeMarkersForStep: step error: error];
      }),
    VEMakingOperation(@"addSubtitles", @"Adds subtitles to those there are. "
      @"Only one is shown at a time.", @[
        [[VEParameter(@"subtitles", VEAgentRecords, @"The new ones.")
          fields: texts()] needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self addSubtitlesForStep: step replacing: NO error: error];
      }),
    VEOperation(@"changeSubtitle", @"Changes the words or the times of one "
      @"subtitle.", @[
        [VEParameter(@"subtitle", VEAgentSubtitle, @"The subtitle.") needed],
        VEParameter(@"start", VEAgentMoment, @"When it comes up."),
        VEParameter(@"end", VEAgentMoment, @"When it goes away."),
        VEParameter(@"text", VEAgentText, @"What it says.") ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self changeSubtitleForStep: step error: error];
      }),
    VEOperation(@"removeSubtitles", @"Takes subtitles away.", @[
        [VEParameter(@"subtitles", VEAgentSubtitles, @"The subtitles.")
          needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self removeSubtitlesForStep: step error: error];
      }),
    VEOperation(@"replaceSubtitles", @"Puts other subtitles in the place of "
      @"all there are; an empty list removes them all.", @[
        [[VEParameter(@"subtitles", VEAgentRecords, @"All subtitles of the "
                      @"film.") fields: texts()] needed] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self addSubtitlesForStep: step replacing: YES error: error];
      }) ];
}

@end
