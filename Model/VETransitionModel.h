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

/* Transition attached to a clip boundary. A clip with no transition object
 * means a plain cut; attaching one describes how this clip blends with its
 * neighbour at that edge. */
@interface VETransitionModel : NSObject <NSCopying>

@property (nonatomic, copy) NSString *transitionID;
@property (nonatomic, assign) double durationSeconds;

+ (instancetype)transitionWithID:(NSString *)transitionID
                 durationSeconds:(double)durationSeconds;
+ (instancetype)transitionWithSerializedRepresentation:(NSDictionary *)dict;
- (NSDictionary *)serializedRepresentation;

@end
