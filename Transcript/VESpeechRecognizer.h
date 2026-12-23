/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VESpokenWord;

/* A model that recognizes speech: larger ones make fewer mistakes and take
 * longer. */
@interface VESpeechModel : NSObject

@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, copy) NSString *name;
/* Of the file, in bytes. */
@property (nonatomic, readonly) unsigned long long size;
@property (nonatomic, readonly) BOOL isInstalled;
@property (nonatomic, readonly) BOOL isEnglishOnly;
/* Whether another application uses the same file, and whether VideoEdit has
 * downloaded it and may remove it. */
@property (nonatomic, assign) BOOL isShared;
@property (nonatomic, assign) BOOL canBeRemoved;

+ (instancetype)modelWithIdentifier:(NSString *)identifier
                               name:(NSString *)name
                               size:(unsigned long long)size
                          installed:(BOOL)installed
                        englishOnly:(BOOL)englishOnly;

@end

/* On the main thread. Nothing is called any more after -cancel. */
@protocol VESpeechRecognizerDelegate <NSObject>
/* Some words that belong together, with the seconds of the file, in the order
 * of the ranges that were asked for. The language can be nil. */
- (void)speechRecognizer:(id)recognizer
       didRecognizeWords:(NSArray<VESpokenWord *> *)words
                language:(NSString *)language;
/* The part of the work that is done, 0 to 1. */
- (void)speechRecognizer:(id)recognizer didReach:(double)part;
/* Nil when everything was recognized. */
- (void)speechRecognizer:(id)recognizer didEndWithError:(NSError *)error;
@end

/* Recognizes the speech in one file, once, in the background. */
@protocol VESpeechRecognizer <NSObject>
/* Pairs of a beginning and an end in seconds. Without a language it is found
 * out from the sound. The vocabulary are words to expect. */
- (BOOL)recognizeFile:(NSString *)path
               ranges:(NSArray<NSArray<NSNumber *> *> *)ranges
             language:(NSString *)language
           vocabulary:(NSArray<NSString *> *)vocabulary
             delegate:(id<VESpeechRecognizerDelegate>)delegate
                error:(NSError **)error;
- (void)pause;
- (void)resume;
- (void)cancel;
@end

@protocol VESpeechDownloadDelegate <NSObject>
- (void)speechDownload:(id)download didReach:(double)part;
- (void)speechDownload:(id)download didEndWithError:(NSError *)error;
@end

@protocol VESpeechDownload <NSObject>
- (void)cancel;
@end

/* What recognizes speech on this computer. Everything happens on this
 * computer; only a model is fetched from the network, when the user asks
 * for it. */
@protocol VESpeechService <NSObject>
/* Whether there is anything that can recognize speech. */
- (BOOL)isAvailable;
- (NSArray<VESpeechModel *> *)models;
/* The one that suits this computer. */
- (NSString *)recommendedModelID;
/* Codes such as "de". */
- (NSArray<NSString *> *)languages;
/* Owned by the caller only as long as it is used. */
- (id<VESpeechRecognizer>)recognizerWithModelID:(NSString *)modelID;
- (BOOL)removeModelWithID:(NSString *)modelID error:(NSError **)error;
/* Only ever called because the user asked for it. */
- (id<VESpeechDownload>)downloadModelWithID:(NSString *)modelID
  delegate:(id<VESpeechDownloadDelegate>)delegate;
@end
