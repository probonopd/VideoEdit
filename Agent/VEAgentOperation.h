/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEAgentStep;
@class VEClip;
@class VECommand;
@class VEMediaAsset;
@class VEProject;
@class VESubtitle;
@class VETimeline;
@class VETimelineMarker;
@class VETrack;

/* What the operations of the AI interface are made from: their parameters,
 * the operations, and one of them as it is carried out. Knows the model and
 * the commands, but no document and no window. */

typedef NS_ENUM(NSInteger, VEAgentType)
{
  VEAgentClip,          /* an id, or $name of what an operation made */
  VEAgentClips,         /* one or several of them */
  VEAgentTrack,         /* an id, a name such as "A1", or $name */
  VEAgentAssets,
  VEAgentMarker,
  VEAgentMarkers,
  VEAgentSubtitle,
  VEAgentSubtitles,
  VEAgentMoment,        /* a moment of the film: seconds or HH:MM:SS:FF */
  VEAgentNumber,
  VEAgentInteger,
  VEAgentIntegers,
  VEAgentFlag,
  VEAgentText,
  VEAgentName,
  VEAgentChoice,
  VEAgentColor,         /* #RRGGBB */
  VEAgentArea,          /* x, y, width, height as parts of the frame */
  VEAgentRanges,        /* pairs of moments of the film */
  VEAgentNumbers,       /* a number for each of some names */
  VEAgentRecords        /* a list of objects with parameters of their own */
};

@interface VEAgentParameter : NSObject

@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly) VEAgentType type;
@property (nonatomic, readonly) BOOL isNeeded;

/* Each answers the parameter itself, so that a table reads as one line. */
- (VEAgentParameter *)needed;
- (VEAgentParameter *)from:(double)minimum to:(double)maximum
                      unit:(NSString *)unit;
- (VEAgentParameter *)otherwise:(id)value;
- (VEAgentParameter *)choices:(NSArray<NSString *> *)choices;
- (VEAgentParameter *)fields:(NSArray<VEAgentParameter *> *)fields;

- (NSDictionary *)schema;

@end

VEAgentParameter *VEParameter(NSString *name, VEAgentType type,
                              NSString *sentence);

/* Makes the command for one operation, or answers nil and says why. */
typedef VECommand *(^VEAgentBuilder)(VEAgentStep *step, NSError **error);

@interface VEAgentOperation : NSObject

@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy) NSArray<VEAgentParameter *> *parameters;
@property (nonatomic, readonly, copy) VEAgentBuilder builder;

/* An operation that makes something new can be told a name for it, in "as". */
@property (nonatomic, assign) BOOL makesSomething;

- (NSDictionary *)entry;

@end

VEAgentOperation *VEOperation(NSString *name, NSString *sentence,
                              NSArray<VEAgentParameter *> *parameters,
                              VEAgentBuilder builder);
VEAgentOperation *VEMakingOperation(NSString *name, NSString *sentence,
                                    NSArray<VEAgentParameter *> *parameters,
                                    VEAgentBuilder builder);

/* What the operations of one request share. */
@interface VEAgentRun : NSObject

@property (nonatomic, readonly) VEProject *project;
- (instancetype)initWithProject:(VEProject *)project;

/* For $name; NO when the name is taken. */
- (BOOL)setIDs:(NSArray<NSString *> *)ids forName:(NSString *)name;
- (NSArray<NSString *> *)idsForName:(NSString *)name;
- (NSDictionary<NSString *, NSArray<NSString *> *> *)names;

/* The times of one request are those of the film as it was read, before the
 * first operation. Answers where such a time is now: of the storyline, or of
 * a clip, which can be a part of one that was there. What the request itself
 * added has only the times of now. Nil with an error for a time that an
 * operation took out, or that never was in the clip. */
- (NSNumber *)timeNow:(double)time inClip:(VEClip *)clip
                named:(NSString *)name error:(NSError **)error;

/* The part of a clip that has these times of now, when operations before have
 * cut it into pieces; the clip itself when none has all of them. */
- (VEClip *)partOfClip:(VEClip *)clip atTimes:(NSArray<NSNumber *> *)times;

/* For what the user should know about although it was done as asked. */
- (void)warn:(NSString *)sentence;
- (NSArray<NSString *> *)warnings;

/* The steps so far. What a step does afterwards holds on to the step, and
 * with it to the whole film, until -end lets go of all of them. */
@property (nonatomic, readonly) NSMutableArray<VEAgentStep *> *steps;
- (void)end;

@end

/* One operation while it is carried out. */
@interface VEAgentStep : NSObject

/* Checks everything that can be told without the film as it will be then:
 * unknown and missing parameters, types, ranges and choices. */
- (instancetype)initWithOperation:(VEAgentOperation *)operation
                           values:(NSDictionary *)values
                              run:(VEAgentRun *)run
                            error:(NSError **)error;

@property (nonatomic, readonly) VEAgentOperation *operation;
@property (nonatomic, readonly) VEAgentRun *run;
@property (nonatomic, readonly) VEProject *project;
@property (nonatomic, readonly) VETimeline *timeline;
@property (nonatomic, readonly) NSSize frameSize;

/* What was given, or what the table says otherwise. */
- (BOOL)has:(NSString *)name;
- (double)number:(NSString *)name;
- (NSInteger)integer:(NSString *)name;
- (BOOL)flag:(NSString *)name;
- (NSString *)string:(NSString *)name;
- (NSRect)area:(NSString *)name;
/* Dictionaries with values of the types above, times as numbers. */
- (NSArray *)list:(NSString *)name;
- (NSDictionary<NSString *, NSNumber *> *)numbers:(NSString *)name;

/* What is in the film now. Nil with an error for what is not there. */
- (VEClip *)clip:(NSString *)name error:(NSError **)error;
- (NSArray<VEClip *> *)clips:(NSString *)name error:(NSError **)error;
- (VETrack *)track:(NSString *)name error:(NSError **)error;
- (NSArray<VEMediaAsset *> *)assets:(NSString *)name error:(NSError **)error;
- (NSArray<VETimelineMarker *> *)markers:(NSString *)name
                                   error:(NSError **)error;
- (NSArray<VESubtitle *> *)subtitles:(NSString *)name error:(NSError **)error;

/* Called when the command is done; may refuse what came of it. */
@property (nonatomic, copy) BOOL (^afterwards)(NSError **error);

/* One sentence on what changes. Names, titles and other texts of the film
 * do not belong into it: they are data from outside. */
@property (nonatomic, copy) NSString *text;
/* The ids of what is new. */
@property (nonatomic, copy) NSArray<NSString *> *clipsMade;
/* For a split: the part behind the cut, "$name.right" from then on. */
@property (nonatomic, copy) NSString *rightPart;
@property (nonatomic, copy) NSArray<NSString *> *markersMade;
@property (nonatomic, copy) NSArray<NSString *> *subtitlesMade;
@property (nonatomic, copy) NSArray<NSString *> *tracksMade;
/* Anything else for the answer. */
@property (nonatomic, readonly) NSMutableDictionary *facts;

/* The ids of the clips that came since the step was made, in the order of
 * the film. */
- (NSArray<NSString *> *)clipsSinceThen;

/* Runs -afterwards, takes "as" down and writes the answer. */
- (NSDictionary *)finishWithError:(NSError **)error;

/* "the clip at 12.5 s on V1", "3 clips" */
- (NSString *)placeOfClip:(VEClip *)clip;
- (NSString *)placeOfClips:(NSArray<VEClip *> *)clips;

/* The sentence begins with a place and goes on with this: "The clip at 3 s
 * on V1 plays at 200 %." Said before the clips change. */
- (void)sayOfClips:(NSArray<VEClip *> *)clips one:(NSString *)one
              many:(NSString *)many;

/* NO with an error when one of the clips is a still, has no picture, or no
 * sound; the sentence says what cannot be done with it. */
- (BOOL)checkMoving:(NSArray<VEClip *> *)clips error:(NSError **)error;
- (BOOL)checkPicture:(NSArray<VEClip *> *)clips error:(NSError **)error;
- (BOOL)checkSound:(NSArray<VEClip *> *)clips error:(NSError **)error;

/* One change to all of the clips. */
- (VECommand *)changeClips:(NSArray<VEClip *> *)clips
                      name:(NSString *)name
                  mutation:(void (^)(VEClip *clip))mutation;

/* NO when one of the clips lies over another one on its track. Clips of a
 * track that lie over each other cannot be read, heard or found. */
- (BOOL)checkRoomOfClips:(NSArray<VEClip *> *)clips error:(NSError **)error;

@end

/* "12.5 s", "0.04 s" */
NSString *VESeconds(double seconds);
/* "150 %" */
NSString *VEPercent(double part);
/* "3 clips", "1 clip" */
NSString *VECount(NSUInteger count, NSString *what);

#define VERefuse(...) \
  do { *error = VEAgentError(VEAgentErrorOperation, __VA_ARGS__); \
       return 0; } while (0)
