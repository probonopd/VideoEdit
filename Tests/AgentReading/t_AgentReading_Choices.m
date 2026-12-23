/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What can be put on a clip is listed from the catalogs of the application,
 * complete and with ranges that a command would take. */

#import "VEReadingTest.h"
#import "Testing.h"

#import "VEAgentEditor.h"
#import "VEAgentNames.h"
#import "VEAudioEffect.h"
#import "VEEffectCatalog.h"
#import "VETitleTemplate.h"
#import "VETransitionModel.h"

static BOOL Fits(NSArray *effects)
{
  BOOL fits = [effects count] > 0;
  for (NSDictionary *effect in effects)
    for (NSDictionary *number in effect[@"parameters"])
      if (!([number[@"min"] doubleValue] < [number[@"max"] doubleValue]
            && [number[@"default"] doubleValue]
                 >= [number[@"min"] doubleValue]
            && [number[@"default"] doubleValue]
                 <= [number[@"max"] doubleValue]
            && [number[@"name"] length] > 0))
        {
          printf("%s\n", [[effect description] UTF8String]);
          fits = NO;
        }
  return fits;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  VideoDocument *document = VEReadingDocument();
  NSError *error = nil;
  NSDictionary *all = VEReading(document, @"listChoices", nil, &error);
  PASS([[all[@"effects"] valueForKey: @"id"]
         isEqual: [[VEEffectCatalog allEffects] valueForKey: @"effectID"]],
       "every effect of the catalog is listed");
  PASS(Fits(all[@"effects"]) && Fits(all[@"audioEffects"]),
       "with a range around its default for every number");
  PASS([all[@"audioEffects"] count] == 5, "so are those of the sound");
  NSDictionary *compressor = nil;
  for (NSDictionary *effect in all[@"audioEffects"])
    if ([effect[@"id"] isEqual: @"compressor"])
      compressor = effect;
  PASS([compressor[@"parameters"][0][@"min"] isEqual: @-60]
       && [compressor[@"parameters"][0][@"unit"] isEqual: @"dB"]
       && [compressor[@"parameters"][1][@"unit"] isEqual: @": 1"],
       "with the unit that the inspector shows");
  PASS([[all[@"transitions"] valueForKey: @"id"]
         isEqual: [VETransitionModel offeredTransitionIDs]],
       "the transitions are those offered");
  PASS([all[@"titleStyles"] count] == [[VETitleTemplate allTemplates] count]
       && [all[@"titleStyles"] count] > 0, "title styles are complete");
  NSArray *looks = nil;
  for (NSDictionary *operation in [VEAgentEditor operations])
    if ([operation[@"op"] isEqual: @"applyLook"])
      looks = operation[@"parameters"][@"look"][@"enum"];
  PASS([looks count] > 1
       && [[@[ @"none" ] arrayByAddingObjectsFromArray:
             [all[@"looks"] valueForKey: @"id"]] isEqual: looks],
       "the looks are those that applyLook takes");
  BOOL same = YES;
  for (NSDictionary *effect in all[@"audioEffects"])
    for (NSDictionary *number in effect[@"parameters"])
      {
        NSArray<NSNumber *> *range = [VEAudioEffect
          rangeOfParameter: number[@"name"]
                    ofType: [VEAudioEffect typeForEffectID: effect[@"id"]]];
        same = same
          && [number[@"min"] doubleValue] == [range[0] doubleValue]
          && [number[@"max"] doubleValue] == [range[1] doubleValue]
          && [number[@"default"] doubleValue] == [range[2] doubleValue];
      }
  PASS(same, "the ranges of the sound are those that a change is held to");
  VEAutoMotionPreset preset = VEAutoMotionPresetNone;
  PASS([all[@"motion"] count] == 6
       && VEAgentMotionFromName(all[@"motion"][5][@"id"], &preset)
       && preset == VEAutoMotionPresetPanAndZoom
       && !VEAgentMotionFromName(@"Zoom", &preset),
       "motion has names that lead back to it");
  PASS([all[@"keyframes"] count] == 6 && [all[@"keyframeStyles"] count] == 3,
       "what can have keyframes is listed");
  printf("all choices: %lu characters, %.3f s\n",
         (unsigned long)[VEAgentJSONString(all) length],
         VEReadingLongestPause());

  NSDictionary *one = VEReading(document, @"listChoices",
                                @{ @"kind": @"effects" }, &error);
  PASS([one count] == 1 && [one[@"effects"][0][@"help"] length] > 0,
       "one kind comes with what each does");
  printf("effects explained: %lu characters\n",
         (unsigned long)[VEAgentJSONString(one) length]);
  PASS([[VEReadingError(document, @"listChoices", @{ @"kind": @"fonts" })
          localizedDescription] rangeOfString: @"titleStyles"].location
         != NSNotFound, "an unknown kind is answered with the known ones");
  NSDictionary *described = VEReading(document, @"listChoices",
    @{ @"operations": @[ @"setKeyframes", @"cropClips" ] }, &error);
  PASS([described count] == 1 && [described[@"operations"] count] == 2
       && described[@"operations"][0][@"parameters"][@"keyframes"] != nil
       && described[@"operations"][1][@"parameters"][@"left"] != nil,
       "operations are described with all parameters (%s)",
       [[(described ?: (id)error) description] UTF8String]);
  PASS([[VEReadingError(document, @"listChoices",
          @{ @"operations": @[ @"explode" ] }) localizedDescription]
         rangeOfString: @"one of addClips"].location != NSNotFound
       && VEReadingError(document, @"listChoices", @{ @"kind": @"looks",
            @"operations": @[ @"cropClips" ] }) != nil
       && VEReadingError(document, @"listChoices",
            @{ @"operations": @"cropClips" }) != nil
       && VEReadingError(document, @"listChoices",
            @{ @"operations": @[ @1 ] }) != nil,
       "an unknown one is refused, and two questions at once");
  VEReadingEnd(document);
  [arp release];
  return 0;
}
