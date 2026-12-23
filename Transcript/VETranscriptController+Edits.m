/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETranscriptController+Edits.h"

#import "AppDelegate+Speech.h"
#import "MainWindowController.h"
#import "TimelineController.h"
#import "VEAssetCommands.h"
#import "VEClip.h"
#import "VEEditingCommands.h"
#import "VEErrorPanel.h"
#import "VEFilmEdits.h"
#import "VEFilmSpeech.h"
#import "VEMediaAsset.h"
#import "VENumberText.h"
#import "VEProject.h"
#import "VEProject+Speech.h"
#import "VESoundLevels.h"
#import "VESpeechCuts.h"
#import "VESpeechStore.h"
#import "VESpeechSubtitles.h"
#import "VESuggestionDialog.h"
#import "VETimecode.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VETimelineView.h"
#import "VETranscript.h"
#import "VETranscriptTexts.h"
#import "VETranscriptView.h"
#import "VideoDocument.h"
#import "ViewerController.h"

#include <math.h>

/* The sound goes out and comes back in this time at a cut, so that it does
 * not click. */
static const double kSoundFade = 0.03;
/* What may stay of a pause, in seconds, and what is suggested. */
static const double kKept[] = { 0.2, 0.4, 0.7, 1.0 };
static const NSInteger kUsualKept = 1;
/* How long a pause is before a chapter. */
static const double kChapterPause[] = { 2.0, 3.0, 5.0 };

@implementation VETranscriptController (Edits)

- (NSWindow *)projectWindow
{
  return [self.document.mainWindowController window];
}

- (void)look:(double)time
{
  [self.document.timelineController setPlayheadTime: time];
  [self.document.viewerController showTimelineAtTime: time];
}

- (NSString *)placeText:(double)time
{
  return [VETimecode stringFromSeconds: time
                                   fps: self.document.project.settings.fps];
}

- (void)execute:(VECommand *)command
{
  VECommandStack *stack = self.document.commandStack;
  [stack endCoalescing];
  if (![stack executeCommand: command])
    {
      NSBeep();
      return;
    }
  [self.document.timelineController refreshAfterModelChange: self];
}

#pragma mark - Subtitles and chapters

- (BOOL)mayReplaceSubtitles:(NSUInteger)count
{
  NSAlert *alert = [[[NSAlert alloc] init] autorelease];
  [alert setMessageText: TL(@"Replace the subtitles?")];
  [alert setInformativeText: [NSString stringWithFormat:
    TL(@"The film has %lu subtitles already. They go when new ones are made "
       @"of what is said."), (unsigned long)count]];
  [alert addButtonWithTitle: TL(@"Replace")];
  [alert addButtonWithTitle: TL(@"Cancel")];
  return [alert runModal] == NSAlertFirstButtonReturn;
}

- (void)makeSubtitles
{
  VEProject *project = self.document.project;
  NSArray<VESubtitle *> *subtitles =
    [VESpeechSubtitles subtitlesOfTranscript: [self transcript]
                                  filmLength: [project.timeline
                                                totalDuration]];
  NSUInteger before = [project.subtitles count];
  if ([subtitles count] == 0
      || (before > 0 && ![self mayReplaceSubtitles: before]))
    return;
  [self execute: [[[VESetSubtitlesCommand alloc]
    initWithProject: project subtitles: subtitles
               name: TL(@"Subtitles from Speech")] autorelease]];
}

- (void)suggestChapters
{
  VETimeline *timeline = self.document.project.timeline;
  VETranscript *transcript = [self transcript];
  double before = [self.document.timelineController playheadTime];
  __block NSArray<VEChapterPlace *> *places = nil;
  VESuggestionDialog *dialog = [[[VESuggestionDialog alloc]
    initWithTitle: TL(@"Chapters from Pauses")
      choiceLabel: TL(@"Pause:")
          choices: @[ TL(@"at least 2 seconds"), TL(@"at least 3 seconds"),
                      TL(@"at least 5 seconds") ]
          toolTip: TL(@"A new subject often begins after a longer pause. The "
                      @"longer it has to be, the fewer chapters there are.")
     confirmTitle: TL(@"Add Chapters")] autorelease];
  dialog.choice = 1;
  dialog.lines = ^NSArray<NSString *> *(NSInteger choice) {
    NSMutableArray<VEChapterPlace *> *open = [NSMutableArray array];
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (VEChapterPlace *place in
           [VEChapterPlace placesInTranscript: transcript
                                afterPausesOf: kChapterPause[choice]])
      {
        BOOL taken = NO;
        for (VETimelineMarker *marker in timeline.markers)
          if (fabs(marker.time - place.time) < 1.0)
            taken = YES;
        if (taken)
          continue;
        [open addObject: place];
        [lines addObject: [NSString stringWithFormat: @"%@   %@",
          [self placeText: place.time], place.label]];
      }
    [places release];
    places = [open retain];
    return lines;
  };
  dialog.summary = ^NSString *(NSIndexSet *wanted) {
    (void)wanted;
    return [places count] == 0
      ? TL(@"There is no pause of this length without a marker.")
      : TL(@"Markers with a name are the chapters of the exported film:");
  };
  dialog.show = ^(NSUInteger line) {
    [self look: places[line].time];
  };
  NSIndexSet *wanted = [dialog runModalForWindow: [self projectWindow]];
  [self look: before];
  NSMutableArray<VECommand *> *commands = [NSMutableArray array];
  for (VEChapterPlace *place in
         wanted == nil ? @[] : [places objectsAtIndexes: wanted])
    [commands addObject: [[[VEAddMarkerCommand alloc]
      initWithTimeline: timeline time: place.time label: place.label]
      autorelease]];
  [places release];
  if ([commands count] > 0)
    [self execute: [[[VEGroupCommand alloc]
      initWithName: TL(@"Chapters from Pauses") commands: commands]
      autorelease]];
}

#pragma mark - Cutting by the text

/* The loudest of what is heard at a time, as far as it was measured. */
- (double (^)(double))filmLevel
{
  VEProject *project = self.document.project;
  NSMutableArray<NSArray *> *heard = [NSMutableArray array];
  for (VEClip *clip in [project clipsHeard])
    {
      NSString *path = [[project assetWithID: clip.assetID].fileURL path];
      VESoundLevels *levels = path == nil ? nil
        : [[VESpeechStore sharedStore] levelsOfFile: path];
      if (levels != nil)
        [heard addObject: @[ clip, levels ]];
    }
  return [[^double(double time) {
    double loudest = NAN;
    for (NSArray *entry in heard)
      {
        VEClip *clip = entry[0];
        if (time < clip.timelineStart || time > clip.timelineEnd)
          continue;
        double rate = [clip mediaSecondsPerSecond];
        double passed = (time - clip.timelineStart) * rate;
        double there = clip.reversed ? clip.sourceOut - passed
                                     : clip.sourceIn + passed;
        double level = [entry[1] highestLevelFrom: there - 0.015
                                               to: there + 0.015];
        if (isnan(loudest) || level > loudest)
          loudest = level;
      }
    return loudest;
  } copy] autorelease];
}

- (VESpeechCuts *)cuts
{
  VEProject *project = self.document.project;
  return [[[VESpeechCuts alloc] initWithTranscript: [self transcript]
    framesPerSecond: project.settings.fps
         filmLength: [project.timeline totalDuration]
              level: [self filmLevel]] autorelease];
}

- (void)cutRanges:(NSArray<NSArray<NSNumber *> *> *)ranges
             name:(NSString *)name
{
  if ([ranges count] == 0)
    return;
  double first = [ranges[0][0] doubleValue];
  [self execute: [VEFilmEdits commandToCutRanges: ranges
    soundFade: kSoundFade name: name inProject: self.document.project]];
  [self look: first];
}

- (void)cutSelection
{
  VETranscriptView *text = [self transcriptView];
  if (![self isShown] || text.selection.length == 0)
    return;
  [self cutRanges: [[self cuts] rangesOfItems: text.selection]
             name: TL(@"Ripple Delete Words")];
}

/* The sentences that say about the same as the one that is selected. */
- (NSArray<NSValue *> *)otherTakes
{
  VETranscriptView *text = [self transcriptView];
  if (![self isShown] || text.selection.length == 0)
    return @[];
  NSUInteger here = text.selection.location;
  NSMutableArray<NSValue *> *others = [NSMutableArray array];
  for (NSValue *sentence in [text retakeOfItem: here])
    if (!NSLocationInRange(here, [sentence rangeValue]))
      [others addObject: sentence];
  return others;
}

- (void)keepOnlyThisTake
{
  NSArray<NSValue *> *others = [self otherTakes];
  if ([others count] == 0)
    return;
  /* The pause after an attempt goes along with it. */
  NSArray<VETranscriptItem *> *items = [self transcript].items;
  NSMutableArray<NSValue *> *groups = [NSMutableArray array];
  for (NSValue *sentence in others)
    {
      NSRange range = [sentence rangeValue];
      if (NSMaxRange(range) < [items count]
          && items[NSMaxRange(range)].isPause)
        range.length++;
      [groups addObject: [NSValue valueWithRange: range]];
    }
  [self cutRanges: [[self cuts] rangesOfItemGroups: groups]
             name: TL(@"Keep Only This Take")];
}

- (void)suggestShorterPauses
{
  VESpeechCuts *cuts = [self cuts];
  NSArray<VETranscriptItem *> *items = [self transcript].items;
  NSMutableArray<NSNumber *> *among = nil;
  if ([self isShown])
    {
      NSRange selection = [self transcriptView].selection;
      for (NSUInteger i = selection.location; i < NSMaxRange(selection); i++)
        if (items[i].isPause)
          {
            if (among == nil)
              among = [NSMutableArray array];
            [among addObject: @(i)];
          }
    }
  double before = [self.document.timelineController playheadTime];
  __block NSArray<NSNumber *> *pauses = nil;
  __block double kept = 0.0;
  VESuggestionDialog *dialog = [[[VESuggestionDialog alloc]
    initWithTitle: TL(@"Shorten Pauses")
      choiceLabel: TL(@"Keep:")
          choices: @[ TL(@"0.2 seconds"), TL(@"0.4 seconds"),
                      TL(@"0.7 seconds"), TL(@"1 second") ]
          toolTip: TL(@"What is left of each pause. Less than 0.4 seconds "
                      @"sounds hurried.")
     confirmTitle: TL(@"Shorten")] autorelease];
  dialog.choice = kUsualKept;
  dialog.lines = ^NSArray<NSString *> *(NSInteger choice) {
    kept = kKept[choice];
    NSMutableArray<NSNumber *> *long_ = [NSMutableArray array];
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSNumber *index in [cuts pausesLongerThan: kept])
      {
        if (among != nil && ![among containsObject: index])
          continue;
        VETranscriptItem *pause = items[[index unsignedIntegerValue]];
        [long_ addObject: index];
        [lines addObject: [VENumberText stringWithFormat:
          TL(@"%@   %.1f seconds"), [self placeText: pause.start],
          pause.duration]];
      }
    [pauses release];
    pauses = [long_ retain];
    return lines;
  };
  dialog.summary = ^NSString *(NSIndexSet *wanted) {
    if ([pauses count] == 0)
      return TL(@"There is no pause that is longer.");
    return [VENumberText stringWithFormat:
      TL(@"The film gets %.1f seconds shorter:"),
      [VESpeechCuts lengthOfRanges:
        [cuts rangesOfPauses: [pauses objectsAtIndexes: wanted]
                     leaving: kept]]];
  };
  dialog.show = ^(NSUInteger line) {
    [self look: items[[pauses[line] unsignedIntegerValue]].start];
  };
  NSIndexSet *wanted = [dialog runModalForWindow: [self projectWindow]];
  [self look: before];
  if ([wanted count] > 0)
    [self cutRanges: [cuts rangesOfPauses: [pauses objectsAtIndexes: wanted]
                                  leaving: kept]
               name: TL(@"Shorten Pauses")];
  [pauses release];
}

#pragma mark - Menus

+ (BOOL)handlesAction:(SEL)action
{
  const SEL ours[] = {
    @selector(showTranscript:), @selector(recognizeSpeech:),
    @selector(subtitlesFromSpeech:), @selector(chaptersFromPauses:),
    @selector(shortenPauses:), @selector(cutWords:),
    @selector(keepOnlyThisTake:), @selector(correctWord:) };
  for (NSUInteger i = 0; i < sizeof(ours) / sizeof(ours[0]); i++)
    if (sel_isEqual(action, ours[i]))
      return YES;
  return NO;
}

- (NSString *)reasonAgainstAction:(SEL)action
{
  VEProject *project = self.document.project;
  if (sel_isEqual(action, @selector(showTranscript:)))
    return nil;
  if (sel_isEqual(action, @selector(recognizeSpeech:)))
    {
      if ([[self assetsToRecognizeNow] count] > 0)
        return nil;
      return [[self.document.speech assetsAtWork] count] > 0
        ? TL(@"The speech is being recognized.")
        : [[project clipsHeard] count] > 0
        ? TL(@"The words of this film are known already.")
        : TL(@"There is no sound in the film.");
    }
  VETranscript *transcript = [self transcript];
  if ([[transcript words] count] == 0)
    return TL(@"Recognize the speech of the film first.");
  if (sel_isEqual(action, @selector(shortenPauses:)))
    return [[[[VESpeechCuts alloc] initWithTranscript: transcript
        framesPerSecond: project.settings.fps filmLength: 0.0 level: nil]
          autorelease] pausesLongerThan: kKept[0]].count > 0 ? nil
      : TL(@"There is no pause in the film.");
  NSRange selection = [self isShown] ? [self transcriptView].selection
                                     : NSMakeRange(0, 0);
  if (sel_isEqual(action, @selector(cutWords:)))
    return selection.length > 0 ? nil
      : TL(@"Select words in the transcript first.");
  if (sel_isEqual(action, @selector(correctWord:)))
    return selection.length == 1
           && !transcript.items[selection.location].isPause ? nil
      : TL(@"Select one word in the transcript first.");
  if (sel_isEqual(action, @selector(keepOnlyThisTake:)))
    return [[self otherTakes] count] > 0 ? nil
      : TL(@"Select a sentence in the transcript that was said several "
           @"times; these have an orange mark.");
  return nil;
}

+ (NSString *)explanationOfAction:(SEL)action
{
  if (sel_isEqual(action, @selector(showTranscript:)))
    return TL(@"The words that are spoken in the film, in their order. Click "
              @"one to go there.");
  if (sel_isEqual(action, @selector(recognizeSpeech:)))
    return TL(@"Speech recognition: writes down what is said in the selected "
              @"clips, or in the whole film. It works in the background on "
              @"this computer; nothing is sent anywhere.");
  if (sel_isEqual(action, @selector(subtitlesFromSpeech:)))
    return TL(@"Puts the words under the picture while they are said, for "
              @"everybody who watches without sound. They can be changed "
              @"like all subtitles.");
  if (sel_isEqual(action, @selector(chaptersFromPauses:)))
    return TL(@"Suggests chapters, to which a player can jump, where a new "
              @"sentence begins after a long pause.");
  if (sel_isEqual(action, @selector(shortenPauses:)))
    return TL(@"Takes the middle out of the pauses between the words, with "
              @"the picture and all other sounds. The film gets shorter.");
  if (sel_isEqual(action, @selector(cutWords:)))
    return TL(@"Ripple Delete: takes the selected words out of the film "
              @"together with the picture and all other sounds. What comes "
              @"later moves up.");
  if (sel_isEqual(action, @selector(keepOnlyThisTake:)))
    return TL(@"Retake: a sentence that was said again because it went "
              @"wrong. Keeps the selected one and cuts the other attempts "
              @"out of the film.");
  if (sel_isEqual(action, @selector(correctWord:)))
    return TL(@"Writes another word in the transcript. The film stays as it "
              @"is.");
  return nil;
}

@end
