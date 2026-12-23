/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VETranscript;
@class VETranscriptItem;

@protocol VETranscriptViewDelegate <NSObject>
/* The user chose a word or a pause: the film is wanted there. */
- (void)transcriptView:(id)view didGoToItem:(VETranscriptItem *)item;
- (void)transcriptViewDidChangeSelection:(id)view;
- (void)transcriptViewDidRequestDelete:(id)view;
- (void)transcriptView:(id)view didCorrectItem:(VETranscriptItem *)item
                    to:(NSString *)text;
- (void)transcriptViewDidRequestTogglePlayback:(id)view;
/* For the items that are selected. */
- (NSMenu *)menuForTranscriptView:(id)view;
@end

/* Shows a transcript as a running text and lets the user choose words in it
 * like in a text. Lays out and draws the words itself: only what is visible
 * costs time, so that an hour of speech scrolls like a minute. */
@interface VETranscriptView : NSView

@property (nonatomic, assign) id<VETranscriptViewDelegate> delegate;

/* Another one keeps the place that is seen; the selection goes when it is
 * not about the same words any more. */
@property (nonatomic, retain) VETranscript *transcript;

/* Items; empty when none is. */
@property (nonatomic, assign) NSRange selection;

/* What is said now; NSNotFound for nothing. */
@property (nonatomic, assign) NSUInteger currentIndex;

/* What was searched for, as ranges of items, and which of them is meant. */
- (void)setMatches:(NSArray<NSValue *> *)matches current:(NSUInteger)current;

/* Sentences that were said several times, marked in the margin and by their
 * colour. */
@property (nonatomic, copy) NSArray<NSArray<NSValue *> *> *retakes;
/* The group that an item belongs to, or nil. */
- (NSArray<NSValue *> *)retakeOfItem:(NSUInteger)index;

/* Scrolls only when it is not visible. */
- (void)revealItem:(NSUInteger)index;

/* Where an item is, for tests and for whoever points at it. */
- (NSRect)rectOfItem:(NSUInteger)index;
- (NSUInteger)itemAtPoint:(NSPoint)point;

/* Lets the user write another word in the place of an item. */
- (void)correctItem:(NSUInteger)index;
/* The field for that while it is open. */
- (NSTextField *)correctionField;

/* A pause as it is written: "[4.2 s]". */
+ (NSString *)textOfPause:(VETranscriptItem *)pause;

@end
