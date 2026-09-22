/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const VETransitionCut;
extern NSString * const VETransitionDissolve;
extern NSString * const VETransitionFadeToBlack;
extern NSString * const VETransitionFadeFromBlack;
extern NSString * const VETransitionFadeToWhite;
extern NSString * const VETransitionFadeFromWhite;
extern NSString * const VETransitionWipeLeft;
extern NSString * const VETransitionWipeRight;
extern NSString * const VETransitionSmoothDissolve;
extern NSString * const VETransitionAdditiveDissolve;
extern NSString * const VETransitionNonAddDissolve;
extern NSString * const VETransitionRandomDissolve;

/* Moves: the arriving picture travels over the one it replaces, the way
 * the effects machines of broadcast television did it. */
extern NSString * const VETransitionSqueeze;
extern NSString * const VETransitionGrowIn;
extern NSString * const VETransitionFlyIn;

/* Which boundary slot of a clip hosts a transition (SPEC 16). */
typedef NS_ENUM(NSInteger, VETransitionEdge)
{
  VETransitionEdgeIn = 0,
  VETransitionEdgeOut = 1
};

/* Transition attached to a clip boundary. A clip with no transition object
 * means a plain cut; attaching one describes how this clip blends with its
 * neighbour at that edge. */
@interface VETransitionModel : NSObject <NSCopying>

@property (nonatomic, copy) NSString *transitionID;
@property (nonatomic, assign) double durationSeconds;

/* The border a move draws around the arriving picture, as a part of the
 * picture's height; 0 for none, never more than a quarter, since a border
 * that wide would be all there is to see. Setting the transition's ID
 * gives it the border that belongs to it. */
@property (nonatomic, assign) double borderWidth;
@property (nonatomic, copy) NSString *borderColorHex;

+ (instancetype)transitionWithID:(NSString *)transitionID
                 durationSeconds:(double)durationSeconds;
+ (instancetype)transitionWithSerializedRepresentation:(NSDictionary *)dict;
- (NSDictionary *)serializedRepresentation;

/* Crossfading types (dissolves, wipes) need both clips at once, so on the
 * storyline they overlap the two clips by their duration. */
- (BOOL)overlapsClips;

/* The transitions offered to the user, in that order. The other IDs stay
 * readable from older projects: the From fades act like their To
 * counterparts, the dissolve variants like a plain dissolve. */
+ (NSArray<NSString *> *)offeredTransitionIDs;

/* Whether the arriving picture is moved over the outgoing one instead of
 * being blended with it. The outgoing picture is held while it happens. */
+ (BOOL)isMoveTransitionID:(NSString *)transitionID;

/* User-visible name, also for the IDs that are no longer offered. */
+ (NSString *)displayNameForTransitionID:(NSString *)transitionID;

@end
