/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

#import "VEAgentControllerPrivate.h"
#import "VEAgentSupport.h"
#import "VEBatchCommand.h"
#import "VEEditingCommands.h"
#import "VEProject.h"
#import "VideoDocument.h"

const NSUInteger VEMostOperations = 500;

@implementation VEAgentEditor

+ (NSArray<VEAgentOperation *> *)allOperations
{
  static NSArray<VEAgentOperation *> *all = nil;
  if (all == nil)
    {
      NSMutableArray *operations = [NSMutableArray array];
      [operations addObjectsFromArray: [self clipOperations]];
      [operations addObjectsFromArray: [self speedOperations]];
      [operations addObjectsFromArray: [self soundOperations]];
      [operations addObjectsFromArray: [self titleOperations]];
      [operations addObjectsFromArray: [self transitionOperations]];
      [operations addObjectsFromArray: [self recordingOperations]];
      [operations addObjectsFromArray: [self pictureOperations]];
      [operations addObjectsFromArray: [self effectOperations]];
      [operations addObjectsFromArray: [self projectOperations]];
      all = [operations copy];
    }
  return all;
}

+ (NSArray<NSDictionary *> *)operations
{
  NSMutableArray *entries = [NSMutableArray array];
  for (VEAgentOperation *operation in [self allOperations])
    [entries addObject: [operation entry]];
  return entries;
}

+ (VEAgentOperation *)operationNamed:(id)name error:(NSError **)error
{
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  for (VEAgentOperation *operation in [self allOperations])
    {
      if ([operation.name isEqual: name])
        return operation;
      [names addObject: operation.name];
    }
  VERefuse(@"\"op\" has to be one of %@, not %@.",
           [names componentsJoinedByString: @", "],
           [name isKindOfClass: [NSString class]]
             ? [NSString stringWithFormat: @"\"%@\"", name]
             : name == nil ? @"nothing" : VEAgentJSONString(name));
}

+ (VEAgentStep *)stepFor:(id)op run:(VEAgentRun *)run error:(NSError **)error
{
  if (![op isKindOfClass: [NSDictionary class]])
    VERefuse(@"An operation has to be an object with \"op\", not %@.",
             VEAgentJSONString(op));
  VEAgentOperation *operation = [self operationNamed: op[@"op"] error: error];
  if (operation == nil)
    return nil;
  NSMutableDictionary *values = [NSMutableDictionary dictionaryWithDictionary: op];
  [values removeObjectForKey: @"op"];
  return [[[VEAgentStep alloc] initWithOperation: operation values: values
                                             run: run error: error] autorelease];
}

+ (id)dryRun:(NSArray *)ops
    document:(VideoDocument *)document
       error:(NSError **)error
{
  NSError *problem = nil;
  id answer = [self dryRun: ops project: document.project error: &problem];
  if (answer == nil && error != NULL)
    *error = problem;
  return answer;
}

+ (id)apply:(NSArray *)ops
      label:(NSString *)label
   document:(VideoDocument *)document
    command:(VECommand **)command
      error:(NSError **)error
{
  if (![label isKindOfClass: [NSString class]] || [label length] == 0)
    {
      if (error != NULL)
        *error = VEAgentError(VEAgentErrorParameters, @"\"label\" is missing: "
          @"some words on the change for the Edit menu, such as \"Cut the "
          @"pauses\".");
      return nil;
    }
  NSError *problem = nil;
  NSMutableDictionary *answer = (id)[self answerForOperations: ops
    label: label project: document.project command: command
    execute: ^BOOL(VECommand *batch) {
      return [[VEAgentController sharedController] executeCommand: batch
                                                           inFilm: document];
    } error: &problem];
  if (answer == nil)
    {
      if (error != NULL)
        *error = problem;
      return nil;
    }
  answer[@"dryRun"] = @NO;
  return answer;
}

@end

@implementation VEAgentEditor (Requests)

+ (VEBatchCommand *)commandForOperations:(NSArray *)ops
                                   label:(NSString *)label
                                 project:(VEProject *)project
                                 changes:(NSMutableArray *)changes
                                     run:(VEAgentRun *)run
                                   error:(NSError **)error
{
  NSString *wrong = nil;
  if (![ops isKindOfClass: [NSArray class]] || [ops count] == 0)
    wrong = @"The operations have to be a list with at least one of them.";
  else if ([ops count] > VEMostOperations)
    wrong = [NSString stringWithFormat: @"One request can have %lu operations "
      @"and this one has %lu. Send them in parts.",
      (unsigned long)VEMostOperations, (unsigned long)[ops count]];
  if (wrong != nil)
    {
      *error = VEAgentError(VEAgentErrorParameters, @"%@", wrong);
      return nil;
    }

  NSMutableArray<VECommandBuilder> *builders = [NSMutableArray array];
  for (id op in ops)
    [builders addObject: [[^VECommand *(NSError **problem) {
      VEAgentStep *step = [self stepFor: op run: run error: problem];
      if (step == nil)
        return nil;
      [run.steps addObject: step];
      return step.operation.builder(step, problem);
    } copy] autorelease]];

  VEBatchCommand *batch = [[[VEBatchCommand alloc] initWithName: label
                                                       builders: builders]
                             autorelease];
  NSDictionary *before = [project plistRepresentation];
  batch.didExecute = ^BOOL(NSUInteger index, VECommand *command,
                           NSError **problem) {
    (void)command;
    NSDictionary *answer = [run.steps[index] finishWithError: problem];
    if (answer == nil)
      return NO;
    [changes addObject: answer];
    if (index + 1 == [ops count]
        && [[project plistRepresentation] isEqual: before])
      {
        *problem = VEAgentError(VEAgentErrorRefused,
          @"The film is like this already. Nothing has changed.");
        return NO;
      }
    return YES;
  };
  return batch;
}

/* The error with the number of the operation it is about. */
+ (NSError *)errorOfCommand:(VEBatchCommand *)batch
{
  NSError *problem = batch.error;
  if ([problem code] == VEAgentErrorRefused
      && [[problem domain] isEqualToString: VEAgentErrorDomain])
    return problem;
  /* A sentence may begin with a place, "the clip at 3 s"; with the name of a
   * parameter it stays as it is. */
  NSString *text = [problem localizedDescription];
  if ([text hasPrefix: @"the "])
    text = [@"T" stringByAppendingString: [text substringFromIndex: 1]];
  return VEAgentOperationError((NSInteger)batch.failedIndex, @"%@", text);
}

/* Where clips lie over each other on tracks other than the storyline: pairs
 * of times, in order and apart from each other, by the id of the track. */
+ (NSDictionary<NSString *, NSArray *> *)overlapsIn:(VETimeline *)timeline
{
  NSMutableDictionary *overlaps = [NSMutableDictionary dictionary];
  for (VETrack *track in timeline.tracks)
    {
      if (track == timeline.mainTrack)
        continue;
      NSMutableArray<NSArray<NSNumber *> *> *places = [NSMutableArray array];
      double reached = 0.0;
      for (VEClip *clip in [track.clips sortedArrayUsingComparator:
             ^NSComparisonResult(VEClip *a, VEClip *b) {
               return [@(a.timelineStart) compare: @(b.timelineStart)];
             }])
        {
          double from = clip.timelineStart;
          double to = MIN(reached, clip.timelineEnd);
          reached = MAX(reached, clip.timelineEnd);
          if (from >= to - 1e-6)
            continue;
          if ([places count] > 0
              && from <= [[places lastObject][1] doubleValue] + 1e-6)
            {
              from = [[places lastObject][0] doubleValue];
              to = MAX(to, [[places lastObject][1] doubleValue]);
              [places removeLastObject];
            }
          [places addObject: @[ @(from), @(to) ]];
        }
      if ([places count] > 0)
        overlaps[track.uniqueID] = places;
    }
  return overlaps;
}

static double Total(NSArray<NSArray<NSNumber *> *> *places)
{
  double total = 0.0;
  for (NSArray<NSNumber *> *place in places)
    total += [place[1] doubleValue] - [place[0] doubleValue];
  return total;
}

/* One sentence for each track on which more lies over each other now. */
+ (NSArray<NSString *> *)textsOfOverlapsIn:(VETimeline *)timeline
                                     since:(NSDictionary *)before
{
  NSDictionary *overlaps = [self overlapsIn: timeline];
  NSMutableArray *texts = [NSMutableArray array];
  for (VETrack *track in timeline.tracks)
    {
      NSArray *places = overlaps[track.uniqueID];
      if (Total(places) <= Total(before[track.uniqueID]) + 1e-3)
        continue;
      NSMutableArray *words = [NSMutableArray array];
      for (NSArray<NSNumber *> *place in places)
        [words addObject: [NSString stringWithFormat: @"from %@ to %@",
          VESeconds([place[0] doubleValue]), VESeconds([place[1] doubleValue])]];
      [texts addObject: [NSString stringWithFormat: @"Clips on %@ now lie "
        @"over each other, %@. Move or trim one of them.",
        [timeline nameForTrack: track],
        [words componentsJoinedByString: @" and "]]];
    }
  return texts;
}

/* How long every transition plays, by its clip and edge. */
+ (NSDictionary<NSString *, NSNumber *> *)transitionsIn:(VETimeline *)timeline
{
  NSMutableDictionary *played = [NSMutableDictionary dictionary];
  for (VEClip *clip in [timeline allClips])
    {
      if (clip.transitionIn != nil)
        played[[clip.uniqueID stringByAppendingString: @" start"]] =
          @([timeline playedLengthOfTransitionAtEdge: VETransitionEdgeIn
                                              ofClip: clip]);
      if (clip.transitionOut != nil)
        played[[clip.uniqueID stringByAppendingString: @" end"]] =
          @([timeline playedLengthOfTransitionAtEdge: VETransitionEdgeOut
                                              ofClip: clip]);
    }
  return played;
}

/* Transitions that play shorter than before and than they were set to. */
+ (NSArray<NSString *> *)textsOfTransitionsIn:(VETimeline *)timeline
                                 shorterThan:(NSDictionary *)before
{
  NSMutableArray *texts = [NSMutableArray array];
  for (VEClip *clip in [timeline allClips])
    for (NSNumber *edge in @[ @(VETransitionEdgeIn), @(VETransitionEdgeOut) ])
      {
        BOOL begins = [edge integerValue] == VETransitionEdgeIn;
        VETransitionModel *transition =
          begins ? clip.transitionIn : clip.transitionOut;
        if (transition == nil
            || [timeline noteOnTransitionAtEdge: [edge integerValue]
                                         ofClip: clip] == nil)
          continue;
        double played = [timeline
          playedLengthOfTransitionAtEdge: [edge integerValue] ofClip: clip];
        NSNumber *old = before[[clip.uniqueID stringByAppendingString:
                                 begins ? @" start" : @" end"]];
        if (old != nil && played > [old doubleValue] - 1e-6)
          continue;
        [texts addObject: [NSString stringWithFormat: @"The transition %@ at "
          @"the %@ of the clip at %@ on %@ now plays for %@ instead of %@, "
          @"because a clip became too short for it.", transition.transitionID,
          begins ? @"start" : @"end", VESeconds(clip.timelineStart),
          [timeline nameForTrack:
            [timeline trackContainingClipID: clip.uniqueID]],
          VESeconds(played), VESeconds(transition.durationSeconds)]];
      }
  return texts;
}

/* Clips that moved along with the storyline and could not stay over their
 * picture, with the seconds that they begin later. */
+ (NSArray<NSString *> *)textsOfDelays:(NSDictionary<NSString *, NSNumber *> *)
  delays in:(VETimeline *)timeline
{
  NSMutableArray *texts = [NSMutableArray array];
  for (NSString *clipID in delays)
    {
      VEClip *clip = [timeline clipWithID: clipID];
      if (clip != nil)
        [texts addObject: [NSString stringWithFormat: @"A clip on %@ now "
          @"begins at %@, %@ later than its picture, because the clip before "
          @"it ends there.",
          [timeline nameForTrack: [timeline trackContainingClipID: clipID]],
          VESeconds(clip.timelineStart), VESeconds([delays[clipID] doubleValue])]];
    }
  return [texts sortedArrayUsingSelector: @selector(compare:)];
}

+ (NSDictionary *)answerForOperations:(NSArray *)ops
                                label:(NSString *)label
                              project:(VEProject *)project
                              command:(VECommand **)command
                              execute:(BOOL (^)(VECommand *command))execute
                                error:(NSError **)error
{
  NSMutableArray *changes = [NSMutableArray array];
  VEAgentRun *run = [[[VEAgentRun alloc] initWithProject: project]
                      autorelease];
  double before = [project.timeline totalDuration];
  NSDictionary *overlapsBefore = [self overlapsIn: project.timeline];
  NSDictionary *playedBefore = [self transitionsIn: project.timeline];
  VEBatchCommand *batch = [self commandForOperations: ops label: label
    project: project changes: changes run: run error: error];
  if (batch == nil)
    return nil;
  NSMutableDictionary<NSString *, NSNumber *> *delays =
    [NSMutableDictionary dictionary];
  id listener = [[NSNotificationCenter defaultCenter]
    addObserverForName: VEClipsGaveWayNotification
                object: project.timeline
                 queue: nil
            usingBlock: ^(NSNotification *note) {
    for (NSString *clipID in [note userInfo])
      delays[clipID] = @([delays[clipID] doubleValue]
                         + [[note userInfo][clipID] doubleValue]);
  }];
  BOOL done = execute(batch);
  [[NSNotificationCenter defaultCenter] removeObserver: listener];
  [run end];
  if (!done)
    {
      *error = [self errorOfCommand: batch];
      return nil;
    }
  if (command != NULL)
    *command = batch;
  NSMutableDictionary *answer = [NSMutableDictionary dictionary];
  answer[@"changes"] = changes;
  answer[@"length"] = @{
    @"before": VEAgentRounded(before, 3),
    @"after": VEAgentRounded([project.timeline totalDuration], 3) };
  NSArray<NSString *> *warnings =
    [[[self textsOfOverlapsIn: project.timeline since: overlapsBefore]
      arrayByAddingObjectsFromArray:
        [self textsOfDelays: delays in: project.timeline]]
      arrayByAddingObjectsFromArray: [run warnings]];
  warnings = [warnings arrayByAddingObjectsFromArray:
    [self textsOfTransitionsIn: project.timeline shorterThan: playedBefore]];
  if ([warnings count] > 0)
    answer[@"warnings"] = warnings;
  if ([[run names] count] > 0)
    answer[@"names"] = [run names];
  return answer;
}

+ (NSDictionary *)dryRun:(NSArray *)ops
                 project:(VEProject *)project
                   error:(NSError **)error
{
  VEProject *copy = [[VEProject projectWithPlist:
    [project plistRepresentation]] autorelease];
  NSMutableDictionary *answer = (id)[self answerForOperations: ops
    label: @"Preview" project: copy command: NULL
    execute: ^BOOL(VECommand *command) {
      return [command isValid] && [command execute];
    } error: error];
  answer[@"dryRun"] = @YES;
  answer[@"note"] = @"Nothing has changed yet. The ids of new clips, markers, "
    @"subtitles and tracks are only examples; use \"as\" and \"$name\".";
  return answer;
}

@end
