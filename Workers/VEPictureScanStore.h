/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Keeps the answers of the scans beside the waveforms. The name of an answer
 * is made of the path, size and date of the file and of the question, so that
 * a file that was written anew is looked at again. */
@interface VEPictureScanStore : NSObject

/* Nil when the file is not there. */
+ (NSString *)nameForFile:(NSString *)path question:(NSString *)question;
+ (NSDictionary *)answerNamed:(NSString *)name;
/* Removes answers that nobody asked for in a month as well. */
+ (void)keepAnswer:(NSDictionary *)answer named:(NSString *)name;

@end
