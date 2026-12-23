/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@interface NSString (VEOrder)

/* The order in which a file manager lists names: without regard to
 * capitals, numbers by their value ("take 2" before "take 10"), by the
 * rules of the user's language. GNUstep got a method for this only after
 * its release 1.31, so VideoEdit does not depend on it. */
- (NSComparisonResult)ve_compareAsName:(NSString *)other;

@end
