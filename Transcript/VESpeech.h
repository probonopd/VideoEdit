/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* A word as it was recognized, with the seconds of the file at which it is
 * said. The times are approximate. */
@interface VESpokenWord : NSObject

/* As written, with the punctuation that belongs to it. */
@property (nonatomic, readonly, copy) NSString *text;
@property (nonatomic, readonly) double start;
@property (nonatomic, readonly) double end;
/* How sure the recognizer is, 0 to 1. */
@property (nonatomic, readonly) double confidence;

+ (instancetype)wordWithText:(NSString *)text start:(double)start
                         end:(double)end confidence:(double)confidence;

/* What a correction of this word is kept under. */
- (NSString *)key;

/* Whether a sentence ends with a word that is written like this. */
+ (BOOL)textEndsSentence:(NSString *)text;
/* A text for comparing: small letters and digits only. */
+ (NSString *)plainText:(NSString *)text;

@end

/* What was said in one file, as far as it was recognized. Does not change:
 * more of it is another object. */
@interface VESpeech : NSObject

/* In the order of their beginning. */
@property (nonatomic, readonly, copy) NSArray<VESpokenWord *> *words;
/* Code of the language, or nil while it is not known. */
@property (nonatomic, readonly, copy) NSString *language;
/* The parts of the file that were recognized: pairs of seconds, in order and
 * apart from each other. */
@property (nonatomic, readonly, copy) NSArray<NSArray<NSNumber *> *> *covered;
/* Nothing is missing. */
@property (nonatomic, readonly) BOOL isComplete;

- (instancetype)initWithWords:(NSArray<VESpokenWord *> *)words
                     language:(NSString *)language
                      covered:(NSArray<NSArray<NSNumber *> *> *)covered
                     complete:(BOOL)complete;

/* With words that were just recognized between two times. Those that were
 * there before in this part are replaced. */
- (VESpeech *)speechByAddingWords:(NSArray<VESpokenWord *> *)words
                         language:(NSString *)language
                             from:(double)from to:(double)to;
- (VESpeech *)completeSpeech;

/* What is still missing of a file of this length, as pairs of a beginning
 * and an end. */
- (NSArray<NSArray<NSNumber *> *> *)missingInLength:(double)length;

/* The first word that is not over at a time; the number of words when there
 * is none. */
- (NSUInteger)indexOfWordAtTime:(double)time;

/* Nil when it is something else. */
+ (instancetype)speechWithPlist:(id)plist;
- (NSDictionary *)plist;

@end
