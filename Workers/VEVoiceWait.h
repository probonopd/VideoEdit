/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEProject;

/* Waits until the voices of a film are ready, having them made if nobody
 * else does. */
@interface VEVoiceWait : NSObject

/* On the main thread. The error is nil when everything is there, and says
 * otherwise which file it is about and why. Neither is called after
 * -cancel, nor before -start has returned. */
- (instancetype)initWithProject:(VEProject *)project
                       progress:(void (^)(double progress))progress
                     completion:(void (^)(NSError *error))completion;

- (void)start;
- (void)cancel;

@end
