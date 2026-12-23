/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VETimeMap;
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

/* The markers and the subtitles of the film. They keep to the moment of the
 * picture that they were at. When it is taken out, a marker goes to the cut.
 * A subtitle lasts as long as what is left of the picture it was over, begins
 * at the cut when its beginning is gone, and goes away when less than 0.1 s
 * of it is left. */
@interface VENoteTies : NSObject

/* Create it before the edit. */
- (instancetype)initWithTimeline:(VETimeline *)timeline;

/* With a map of the storyline from before the edit. */
- (instancetype)initWithTimeline:(VETimeline *)timeline
                             map:(VETimeMap *)map;

/* Call after the edit; again after more of it, it starts from the
 * beginning. */
- (void)follow;

/* Puts both back to where they were. */
- (void)restore;

@end
