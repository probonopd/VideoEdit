/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentEditor+Operations.h"

#import "VEAgentSupport.h"
#import "VEBatchCommand.h"
#import "VEEditingCommands.h"
#import "VEFilmEdits.h"
#import "VEProject.h"

@implementation VEAgentEditor (Transitions)

static VETransitionEdge EdgeOf(VEAgentStep *step)
{
  return [[step string: @"edge"] isEqualToString: @"start"]
    ? VETransitionEdgeIn : VETransitionEdgeOut;
}

+ (VECommand *)addTransitionForStep:(VEAgentStep *)step
                              error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil || ![step checkPicture: clips error: error])
    return nil;
  VETransitionEdge edge = EdgeOf(step);
  NSString *kind = [step string: @"kind"];
  double seconds = [step number: @"seconds"];
  BOOL border = [step has: @"borderWidth"] || [step has: @"borderColor"];
  if (border && ![VETransitionModel isMoveTransitionID: kind])
    VERefuse(@"Only transitions that move a picture over the other one have a "
             @"border: %@.", [[self movingTransitions]
               componentsJoinedByString: @", "]);
  VEProject *project = step.project;
  for (VEClip *clip in clips)
    {
      double longest = [VEFilmEdits longestTransition: kind atEdge: edge
        ofClip: clip inProject: project];
      if (seconds > longest + 1e-6)
        VERefuse(@"At the %@ of %@ this transition can take %@, half of the "
                 @"shorter clip, and not %@.", [step string: @"edge"],
                 [step placeOfClip: clip], VESeconds(longest),
                 VESeconds(seconds));
    }
  double width = border ? [step number: @"borderWidth"] / 100.0 : -1.0;
  NSString *color = [step string: @"borderColor"];
  NSMutableArray<VECommandBuilder> *steps = [NSMutableArray array];
  for (VEClip *clip in clips)
    [steps addObject: [[^VECommand *(NSError **problem) {
      (void)problem;
      return [VEFilmEdits commandToAddTransition: kind seconds: seconds
        borderWidth: width borderColor: color toEdge: edge ofClip: clip
        inProject: project];
    } copy] autorelease]];
  NSString *how = [NSString stringWithFormat: @"a %@ transition of %@ at %@ "
    @"%@.", kind, VESeconds(seconds), [clips count] == 1 ? @"its" : @"their",
    [step string: @"edge"]];
  [step sayOfClips: clips one: [@"gets " stringByAppendingString: how]
              many: [@"get " stringByAppendingString: how]];
  return [[[VEBatchCommand alloc] initWithName: _(@"Add Transition")
                                      builders: steps] autorelease];
}

+ (VECommand *)removeTransitionsForStep:(VEAgentStep *)step
                                  error:(NSError **)error
{
  NSArray<VEClip *> *clips = [step clips: @"clips" error: error];
  if (clips == nil)
    return nil;
  VETimeline *timeline = step.timeline;
  VETransitionEdge edge = EdgeOf(step);
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VEClip *clip in clips)
    {
      BOOL main = [timeline.mainTrack.clips containsObject: clip];
      VETransitionModel *there = edge == VETransitionEdgeOut
        ? clip.transitionOut
        : main ? [timeline transitionBeforeClip: clip] : clip.transitionIn;
      if (there == nil)
        VERefuse(@"There is no transition at the %@ of %@.",
                 [step string: @"edge"], [step placeOfClip: clip]);
      [parts addObject: [[[VERemoveTransitionCommand alloc]
        initWithTimeline: timeline clipID: clip.uniqueID edge: edge]
        autorelease]];
    }
  NSString *how = [NSString stringWithFormat: @"%@ transition at the %@.",
    [clips count] == 1 ? @"its" : @"their", [step string: @"edge"]];
  [step sayOfClips: clips one: [@"loses " stringByAppendingString: how]
              many: [@"lose " stringByAppendingString: how]];
  return [[[VEGroupCommand alloc] initWithName: _(@"Remove Transition")
                                      commands: parts] autorelease];
}

+ (NSArray<NSString *> *)movingTransitions
{
  NSMutableArray<NSString *> *moving = [NSMutableArray array];
  for (NSString *kind in [VETransitionModel offeredTransitionIDs])
    if ([VETransitionModel isMoveTransitionID: kind])
      [moving addObject: kind];
  return moving;
}

+ (NSArray<VEAgentOperation *> *)transitionOperations
{
  NSMutableArray<NSString *> *kinds = [NSMutableArray arrayWithArray:
    [VETransitionModel offeredTransitionIDs]];
  [kinds removeObject: VETransitionCut];
  VEAgentParameter *(^several)(void) = ^{
    return [VEParameter(@"clips", VEAgentClips, @"The clips.") needed];
  };
  VEAgentParameter *(^edge)(void) = ^{
    return [[VEParameter(@"edge", VEAgentChoice, @"At which end of the clip. "
      @"The end of a clip of the storyline and the start of the next one are "
      @"the same cut.") choices: @[ @"start", @"end" ]] otherwise: @"end"];
  };
  return @[
    VEOperation(@"addTransition", @"Puts a transition at the start or the end "
      @"of clips, in the place of one that is there. A dissolve, a wipe or a "
      @"move lets two clips of the storyline overlap, which makes the film "
      @"shorter; a dip to black or white does not.", @[
        several(), edge(),
        [[VEParameter(@"kind", VEAgentChoice, @"Which transition.")
          choices: kinds] needed],
        [[VEParameter(@"seconds", VEAgentNumber, @"How long it takes.")
          from: 0.04 to: 60.0 unit: @"seconds, up to half of the shorter clip"]
          otherwise: @1],
        [[VEParameter(@"borderWidth", VEAgentNumber, @"A border around a "
                      @"picture that moves.")
          from: 0.0 to: 25.0 unit: @"percent of the frame"] otherwise: @2],
        [VEParameter(@"borderColor", VEAgentColor, @"Its color.")
          otherwise: @"#FFFFFF"] ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self addTransitionForStep: step error: error];
      }),
    VEOperation(@"removeTransitions", @"Makes a transition a plain cut "
      @"again.", @[ several(), edge() ],
      ^VECommand *(VEAgentStep *step, NSError **error) {
        return [self removeTransitionsForStep: step error: error];
      }) ];
}

@end
