/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

#import "VEAudioEffect.h"

/* What the media library on this system can do. Its filters come in
 * modules, and a system may lack some of them. The engine never leaves
 * anything out: a film that needs what is missing cannot be shown or
 * exported and the error names it. The interface asks here first and
 * disables what would lead there. */
@interface VEMediaFeatures : NSObject

/* NO as well for an effect that no installed plugin describes. */
+ (BOOL)canUseEffect:(NSString *)effectID;
+ (BOOL)canUseAudioEffect:(VEAudioEffectType)type;
+ (BOOL)canUseTransition:(NSString *)transitionID;
+ (BOOL)canStabilize;
+ (BOOL)canChangeSpeed;
+ (BOOL)canShowSubtitles;

/* The names of all filters, transitions and media services that VideoEdit
 * can ask for and this system does not have; empty on a complete one. */
+ (NSArray<NSString *> *)missingServices;

@end
