/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VETimeline;

/* A keystroke caption belongs to the moment of the recording at which the
 * keys were pressed. This remembers that moment for every caption before
 * an edit and puts the captions there again afterwards, whether the
 * picture was trimmed, cut, moved or got another speed. A caption whose
 * moment is no longer in the film is taken out. */
@interface VECaptionTies : NSObject

- (instancetype)initWithTimeline:(VETimeline *)timeline;

/* Captions over a picture that shows the same as before stay as they are,
 * so one that was moved by hand is left where it was put. */
- (void)follow;

/* Takes back what -follow did. */
- (void)restore;

@end
