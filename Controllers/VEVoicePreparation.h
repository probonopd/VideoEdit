/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VideoDocument;

/* Has the sound of every clip with Enhance Voice made while the user goes
 * on editing, and shows the film anew when one of them is ready. */
@interface VEVoicePreparation : NSObject

/* Does not keep the document, which has to send -stop before it goes. */
- (instancetype)initWithDocument:(VideoDocument *)document;

/* Follows every edit by itself; this is for what is no edit, such as a
 * project that was opened or a file that was found again. */
- (void)update;
- (void)stop;

@end
