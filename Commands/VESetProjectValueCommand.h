/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VECommandStack.h"

@class VEProject;

/* Sets one value of the project itself rather than of a clip, such as its
 * notes or how long a still lasts. The key path starts at the project:
 * "metadata.notes", "settings.defaultImageDuration". A stream of values for
 * the same key path, from a slider or from typing, is one undo step until
 * the stack is told that the gesture ended. */
@interface VESetProjectValueCommand : VECommand

- (instancetype)initWithProject:(VEProject *)project
                        keyPath:(NSString *)keyPath
                          value:(id)value
                           name:(NSString *)name;

@end
