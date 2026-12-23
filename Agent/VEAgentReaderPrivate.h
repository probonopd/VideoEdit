/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReader.h"
#import "VEAgentNames.h"
#import "VEAgentSupport.h"
#import "VEAudioEffect.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VideoDocument.h"

@class VEAgentFootage;

/* What the parts of the reader use of each other.
 *
 * What the film or a file says itself, as opposed to VideoEdit, is only in
 * fields whose names begin with "film", and every answer explains that. */

/* A time as the answers give it: seconds, to the millisecond. */
NSNumber *VEAgentTime (double seconds);
/* Any other number of an answer. */
NSNumber *VEAgentValue (double value);
NSError *VEAgentWrong (NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

/* The schemas of params. */
NSDictionary *VEAgentTimeSchema (NSString *description);
NSDictionary *VEAgentWordSchema (NSArray<NSString *> *words,
                                 NSString *description);
NSDictionary *VEAgentNumberSchema (NSString *type, double minimum,
                                   double maximum, NSString *description);
NSDictionary *VEAgentTextSchema (NSString *description);
NSDictionary *VEAgentParameters (NSDictionary *properties,
                                 NSArray<NSString *> *required);

@interface VEAgentReader (Shared)
/* The params with every time as a number of seconds, or nil and an error
 * when they are not what the schema says. */
+ (NSDictionary *)checkedParams:(NSDictionary *)params
                         schema:(NSDictionary *)schema
                            fps:(double)fps
                          error:(NSError **)error;
/* "from" and "to" of the params, all of the film without them. */
+ (BOOL)range:(double *)from to:(double *)to ofParams:(NSDictionary *)params
     document:(VideoDocument *)document error:(NSError **)error;
+ (VEClip *)clipOfParams:(NSDictionary *)params
                document:(VideoDocument *)document error:(NSError **)error;
@end

@interface VEAgentReader (Film)
+ (NSArray<NSDictionary *> *)filmMethods;
+ (id)describe:(NSDictionary *)params document:(VideoDocument *)document
         error:(NSError **)error;
+ (id)getTimeline:(NSDictionary *)params document:(VideoDocument *)document
            error:(NSError **)error;
+ (id)listMedia:(NSDictionary *)params document:(VideoDocument *)document
          error:(NSError **)error;
+ (id)listMarkers:(NSDictionary *)params document:(VideoDocument *)document
            error:(NSError **)error;
+ (id)getSubtitles:(NSDictionary *)params document:(VideoDocument *)document
             error:(NSError **)error;
/* What a clip is, in a word: video, sound, picture or title. */
+ (NSString *)kindOfClip:(VEClip *)clip inProject:(VEProject *)project;
/* { "filmText" }: the name or the text, words of the film and never ours. */
+ (NSDictionary *)wordsOfClip:(VEClip *)clip inProject:(VEProject *)project;
@end

@interface VEAgentReader (Clip)
+ (NSArray<NSDictionary *> *)clipMethods;
+ (id)getClip:(NSDictionary *)params document:(VideoDocument *)document
        error:(NSError **)error;
/* { "id", "name", "duration" } of a transition; nil for a cut. */
/* The transition at an edge of a clip; "plays" says how long it really lasts
 * when its clips are too short for its duration. */
+ (NSDictionary *)answerForTransitionAtEdge:(VETransitionEdge)edge
                                     ofClip:(VEClip *)clip
                                 inTimeline:(VETimeline *)timeline;
@end

@interface VEAgentReader (Unfinished)
/* What can be measured to be unfinished in a film, a dictionary for each. */
+ (NSArray<NSDictionary *> *)unfinishedInProject:(VEProject *)project;
@end

@interface VEAgentReader (Choices)
+ (NSArray<NSDictionary *> *)choiceMethods;
+ (id)listChoices:(NSDictionary *)params document:(VideoDocument *)document
            error:(NSError **)error;
/* By the name of each number of an effect: "min", "max", "default", "unit". */
+ (NSDictionary<NSString *, NSDictionary *> *)
    numbersOfEffect:(NSString *)effectID;
+ (NSDictionary<NSString *, NSDictionary *> *)
    numbersOfAudioEffect:(VEAudioEffectType)type;
@end

@interface VEAgentReader (Pictures)
+ (NSArray<NSDictionary *> *)pictureMethods;
+ (id)getPicture:(NSDictionary *)params document:(VideoDocument *)document
           error:(NSError **)error;
+ (id)getContactSheet:(NSDictionary *)params document:(VideoDocument *)document
                error:(NSError **)error;
@end

@interface VEAgentReader (Analyze)
+ (NSArray<NSDictionary *> *)analyzeMethods;
+ (id)analyze:(NSDictionary *)params document:(VideoDocument *)document
        error:(NSError **)error;
/* What was found in the picture of a file when the clips were analyzed; nil
 * when they were not. */
+ (NSDictionary *)keptPictureOfFile:(NSString *)path
                         inFootage:(NSArray<VEAgentFootage *> *)footage;
@end
