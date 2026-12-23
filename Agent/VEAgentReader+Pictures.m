/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReaderPrivate.h"

#import "VEAgentJobs.h"
#import "VEAgentPictures.h"
#import "VEBackgroundTask.h"
#import "VEEffectCatalog.h"

#include <math.h>

static const int kUsualWidth = 960;
static const int kUsualSheetWidth = 240;
static const int kUsualCount = 16;
static const int kLeastWidth = 64;

@implementation VEAgentReader (Pictures)

+ (NSArray<NSDictionary *> *)pictureMethods
{
  NSString *part = @"From 0 to 1, a part of the frame.";
  return @[
    @{ @"name": @"getPicture", @"tool": @"get_picture", @"pictures": @YES,
       @"description":
         @"What the film looks like at one moment, with titles and effects, "
         @"or a part of it enlarged. A job. Look at the answer of \"analyze\" "
         @"first: it tells in words where something happens.",
       @"inputSchema": VEAgentParameters (@{
         @"time": VEAgentTimeSchema (@"The moment of the film."),
         @"area": @{ @"type": @"object",
           @"description": @"Only this part of the frame, from its top left.",
           @"properties": @{
             @"x": VEAgentNumberSchema (@"number", 0, 1, part),
             @"y": VEAgentNumberSchema (@"number", 0, 1, part),
             @"width": VEAgentNumberSchema (@"number", 0.02, 1, part),
             @"height": VEAgentNumberSchema (@"number", 0.02, 1, part) },
           @"required": @[ @"x", @"y", @"width", @"height" ],
           @"additionalProperties": @NO },
         @"width": VEAgentNumberSchema (@"integer", kLeastWidth, 8192,
           @"How many pixels wide the picture is, at most what the film has "
           @"there; 960 without it.") }, @[ @"time" ]) },
    @{ @"name": @"getContactSheet", @"tool": @"get_contact_sheet",
       @"pictures": @YES,
       @"description":
         @"Small pictures of the film or a part of it on one sheet, spread "
         @"evenly or at the times given, each with its number and time. A "
         @"job.",
       @"inputSchema": VEAgentParameters (@{
         @"from": VEAgentTimeSchema (@"Where in the film to begin."),
         @"to": VEAgentTimeSchema (@"Where in the film to end."),
         @"count": VEAgentNumberSchema (@"integer", 1, 64,
           @"How many pictures; 16 without it."),
         @"width": VEAgentNumberSchema (@"integer", kLeastWidth, 640,
           @"How many pixels wide each is; 240 without it.") }, nil) } ];
}

/* What the film is now; the user can go on editing it. */
+ (NSDictionary *)filmOfDocument:(VideoDocument *)document
{
  /* The lists of effects are made at their first use, which is not for
   * two threads at once. */
  [VEEffectCatalog allEffects];
  return [document.project plistRepresentation];
}

+ (id)answerForTask:(VEBackgroundTask *)task named:(NSString *)name
{
  VEAgentJobs *jobs = [VEAgentJobs sharedJobs];
  return [jobs answerForJob: [jobs startJobNamed: name task: task]];
}

+ (id)getPicture:(NSDictionary *)params document:(VideoDocument *)document
           error:(NSError **)error
{
  VEProjectSettings *settings = document.project.settings;
  double length = [document.project.timeline totalDuration];
  double time = [params[@"time"] doubleValue];
  if (length <= 0.0 || time >= length)
    {
      *error = length <= 0.0
        ? VEAgentError (VEAgentErrorOperation, @"The film is empty.")
        : VEAgentWrong (@"\"time\" is %@ and must be before the end of the "
                        @"film at %@.", VEAgentTime (time),
                        VEAgentTime (length));
      return nil;
    }
  NSDictionary *part = params[@"area"];
  NSRect area = part == nil ? NSMakeRect (0, 0, 1, 1)
    : NSMakeRect ([part[@"x"] doubleValue], [part[@"y"] doubleValue],
                  [part[@"width"] doubleValue], [part[@"height"] doubleValue]);
  if (NSMaxX (area) > 1.0001 || NSMaxY (area) > 1.0001)
    {
      *error = VEAgentWrong (@"\"area\" reaches beyond the frame: x + width "
                             @"and y + height may be 1 at most.");
      return nil;
    }
  int most = MAX (1, (int)floor (settings.width * NSWidth (area)));
  int width = params[@"width"] == nil ? MIN (kUsualWidth, most)
    : [params[@"width"] intValue];
  if (width > most)
    {
      *error = VEAgentWrong (@"\"width\" is %d, but the film has only %d "
                             @"pixels there.", width, most);
      return nil;
    }
  NSDictionary *film = [self filmOfDocument: document];
  VEBackgroundTask *task = [[VEBackgroundTask taskWithWorkBlock:
    ^(VEBackgroundTask *running) {
      NSError *problem = nil;
      NSDictionary *answer = [VEAgentPictures pictureOfFilm: film
        atTime: time area: area width: width task: running error: &problem];
      running.result = answer ?: (id)problem;
    }] autorelease];
  return [self answerForTask: task named: @"getPicture"];
}

+ (id)getContactSheet:(NSDictionary *)params document:(VideoDocument *)document
                error:(NSError **)error
{
  double from = 0.0, to = 0.0;
  if (![self range: &from to: &to ofParams: params document: document
             error: error])
    return nil;
  int count = params[@"count"] == nil ? kUsualCount
    : [params[@"count"] intValue];
  /* Not two of the same frame. */
  int frames =
    (int)MAX (1.0, floor ((to - from) * document.project.settings.fps));
  if (count > frames)
    {
      if (params[@"count"] != nil)
        {
          *error = VEAgentWrong (@"\"count\" is %d, but there are only %d "
                                 @"frames in this range.", count, frames);
          return nil;
        }
      count = frames;
    }
  int width = params[@"width"] == nil ? kUsualSheetWidth
    : [params[@"width"] intValue];
  NSMutableArray *times = [NSMutableArray array];
  for (int i = 0; i < count; i++)
    [times addObject: @(from + (to - from) * (i + 0.5) / count)];
  NSDictionary *film = [self filmOfDocument: document];
  VEBackgroundTask *task = [[VEBackgroundTask taskWithWorkBlock:
    ^(VEBackgroundTask *running) {
      NSError *problem = nil;
      NSDictionary *answer = [VEAgentPictures sheetOfFilm: film
        atTimes: times width: width task: running
        progress: ^(double done) {
          [[VEAgentJobs sharedJobs] setProgress: done ofTask: running];
        } error: &problem];
      running.result = answer ?: (id)problem;
    }] autorelease];
  return [self answerForTask: task named: @"getContactSheet"];
}

@end
