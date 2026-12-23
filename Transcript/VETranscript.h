/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEProject;
@class VESpokenWord;
@class VESpeech;

/* The shortest silence that is shown as a pause. */
extern const double VEShownPause;

/* A word of the film, or a pause between two of them. */
@interface VETranscriptItem : NSObject

@property (nonatomic, readonly) BOOL isPause;
/* What the user reads: the correction, when there is one. Empty for a
 * pause. */
@property (nonatomic, readonly, copy) NSString *text;
/* Seconds of the film. */
@property (nonatomic, readonly) double start;
@property (nonatomic, readonly) double end;
- (double)duration;

/* 0 to 1; a word that the user corrected is certain. */
@property (nonatomic, readonly) double confidence;
/* Where the word comes from. Nil for a pause. */
@property (nonatomic, readonly, copy) NSString *clipID;
@property (nonatomic, readonly, copy) NSString *assetID;
/* What a correction of it is kept under. */
@property (nonatomic, readonly, copy) NSString *key;
/* The seconds of its media, in the direction of the media. */
@property (nonatomic, readonly) double sourceStart;
@property (nonatomic, readonly) double sourceEnd;
@property (nonatomic, readonly) BOOL isCorrected;
/* The user took it out of the text. It is shown struck through, so that it can
 * be brought back, and counts for nothing else. */
@property (nonatomic, readonly) BOOL isRemoved;
/* What was recognized, whatever the user wrote for it. */
@property (nonatomic, readonly, copy) NSString *recognizedText;

/* A pause in which some sound was not recognized yet: something may be said
 * there. */
@property (nonatomic, readonly) BOOL isUnknown;

/* The last word of a sentence. */
@property (nonatomic, readonly) BOOL endsSentence;

@end

/* What is said in the film, in the order in which it is heard. Made anew from
 * what is known about the media whenever the film changes; does not change
 * itself.
 *
 * Only what is heard counts: no muted clips or tracks, nothing beside a track
 * that plays solo, and no held picture. A word that is cut in the middle
 * belongs to the clip that has more than half of it. Two clips that say the
 * same at the same time, such as the sound of a camera and that of the
 * microphone beside it, are read once. */
@interface VETranscript : NSObject

/* What was recognized, by the ID of the media. Where a clip is heard of which
 * nothing is in here, everything is unknown, not a pause. */
- (instancetype)initWithProject:(VEProject *)project
                         speech:(NSDictionary<NSString *, VESpeech *> *)speech;

@property (nonatomic, readonly, copy) NSArray<VETranscriptItem *> *items;
/* The words without the pauses and without what was removed. */
- (NSArray<VETranscriptItem *> *)words;
/* The language of most of the words, or nil. */
@property (nonatomic, readonly, copy) NSString *language;

/* The word or pause at a time of the film: the last one that has begun.
 * NSNotFound before the first. */
- (NSUInteger)indexOfItemAtTime:(double)time;

/* Where a text is found, as ranges of items: several words in a row, the
 * last of which can be the beginning of a word. Without regard to capitals
 * and punctuation; pauses in between do not matter. */
- (NSArray<NSValue *> *)rangesOfText:(NSString *)text;

/* The words that corrections belong to: the correction as @[ its key, its
 * text ] by the key of the word. After a file was recognized again its words
 * have other times; a correction then goes to the nearest one. */
+ (NSDictionary<NSString *, NSArray<NSString *> *> *)
    corrections:(NSDictionary<NSString *, NSString *> *)corrections
       inSpeech:(VESpeech *)speech;

/* Whether some words are found in the same way. */
+ (BOOL)words:(NSArray<VESpokenWord *> *)words containText:(NSString *)text;

/* The sentences, as ranges of items. A sentence ends with its mark or before
 * a pause. */
- (NSArray<NSValue *> *)sentences;
- (NSRange)sentenceAtIndex:(NSUInteger)index;

/* The words of some items as a text to read, with a new line for each
 * paragraph. */
- (NSString *)textOfItems:(NSRange)range;
/* Whether a new paragraph begins with a word: after a pause, unless that is
 * a short one in the middle of a sentence, and where a sentence begins with
 * a clip, so that the text stays readable when its pauses were cut. */
- (BOOL)paragraphBeginsAtIndex:(NSUInteger)index;

/* Sentences that are said again shortly after, which are probably attempts at
 * the same: groups of ranges of items, in the order of the film. Also a
 * sentence that was broken off and begun again. A guess, for a person to
 * decide on. */
- (NSArray<NSArray<NSValue *> *> *)retakes;

@end
