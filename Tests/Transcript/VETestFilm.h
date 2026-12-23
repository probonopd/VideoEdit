/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "VETestSpeech.h"

@class VEMediaAsset;
@class VETranscriptController;
@class VETranscriptView;
@class VideoDocument;

/* A film with a narrated recording, its window on the display and the
 * stand-in for the recognizer. The sound says something at each time where
 * words are. Everything is kept in a folder of its own. */
@interface VETestFilm : NSObject

/* Words with a time each: @[ @[ @0.5, @"Hello there." ], ... ]. The film is
 * as long as given; its picture is grey. */
- (instancetype)initWithWords:(NSArray<NSArray *> *)words
                       length:(double)length;
/* Closes the project and removes the folder. */
- (void)end;

@property (nonatomic, readonly) NSString *folder;
@property (nonatomic, readonly) VETestSpeechService *service;
@property (nonatomic, readonly) VideoDocument *document;
@property (nonatomic, readonly) VEMediaAsset *asset;
- (VETranscriptController *)transcript;
- (VETranscriptView *)text;
/* The words as they can be read, pauses as "[4.2 s]". */
- (NSString *)read;

/* Other words than those that the sound was made for. */
- (void)setWords:(NSArray<NSArray *> *)words;
/* Has all words recognized at once. */
- (void)recognize;

+ (void)run:(double)seconds;
+ (BOOL)wait:(BOOL (^)(void))test;
- (void)clickItem:(NSUInteger)index times:(int)count shift:(BOOL)shift;
- (void)pressKey:(unichar)key;
/* The window as a picture, when VE_SHOTS names a folder for it. */
- (void)shot:(NSString *)name;
+ (void)shotNamed:(NSString *)name;

@end
