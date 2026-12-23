/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VETranscriptItem;
@class VETranscriptView;
@class VideoDocument;

/* The transcript of a project: a pane that takes turns with the media
 * library, so that the picture and the timeline stay in sight while the film
 * is edited by its words. */
@interface VETranscriptController : NSObject

/* Does not keep the document, which has to send -stop before it goes. */
- (instancetype)initWithDocument:(VideoDocument *)document;
- (void)stop;

/* The library with the switch between it and the transcript above. */
- (NSView *)paneWithLibrary:(NSView *)library;

- (BOOL)isShown;
/* Shows the transcript, or the library again. */
- (void)setShown:(BOOL)shown;
/* Also puts the keyboard into it. */
- (void)showTranscript;

- (VETranscriptView *)transcriptView;

/* What was typed into the search field: marks all places and goes to the one
 * at or after the playhead; -1 and 1 go to the one before and after. */
- (void)searchFor:(NSString *)text;
- (void)goToMatch:(NSInteger)step;

/* Has the words of the selected clips recognized, or those of the selected
 * media, or without a selection of everything that is heard in the film. */
- (void)recognizeSpeech;

/* Why an action of the menus cannot be used now, or nil. */
- (NSString *)reasonAgainstAction:(SEL)action;
/* What a term means, or nil. */
+ (NSString *)explanationOfAction:(SEL)action;
/* Whether an action is about speech. */
+ (BOOL)handlesAction:(SEL)action;

@end
