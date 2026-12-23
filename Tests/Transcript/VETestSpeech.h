/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeech.h"
#import "VESpeechRecognizer.h"

/* Takes the place of the recognizer in tests: says what it is told to say,
 * when it is told to. */
@interface VETestRecognizer : NSObject <VESpeechRecognizer>

/* What it was asked for. */
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) NSString *modelID;
@property (nonatomic, readonly) NSString *language;
@property (nonatomic, readonly) NSArray *ranges;
@property (nonatomic, readonly) NSArray *vocabulary;
@property (nonatomic, readonly) BOOL isPaused;
@property (nonatomic, readonly) BOOL isCancelled;

/* The next words, "/" for a second of silence. They begin at a time and
 * last 0.35 s each, with 0.05 s in between. */
- (void)say:(NSString *)text at:(double)start;
- (void)reach:(double)part;
- (void)endWithError:(NSError *)error;

@end

@interface VETestSpeechService : NSObject <VESpeechService>

@property (nonatomic, assign) BOOL available;
/* The only model that is there; nil for none. "tiny" and "small" are
 * known, "small" suits the computer. */
@property (nonatomic, copy) NSString *installed;
@property (nonatomic, assign) BOOL refusesDownloads;
/* Another application uses it as well. */
@property (nonatomic, assign) BOOL shared;
/* All that were asked for; the last one is at work. */
@property (nonatomic, readonly) NSMutableArray<VETestRecognizer *> *recognizers;
@property (nonatomic, readonly) NSMutableArray<NSString *> *downloads;
- (VETestRecognizer *)last;

/* The words of a text as they would be recognized. */
+ (NSArray<VESpokenWord *> *)wordsOf:(NSString *)text at:(double)start;

@end
