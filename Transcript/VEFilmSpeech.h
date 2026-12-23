/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEMediaAsset;
@class VESpeech;
@class VETranscript;
@class VideoDocument;

/* On the main thread, with the document as its object: there is another
 * transcript, or the recognition got further or changed its state. */
extern NSString * const VETranscriptDidChangeNotification;
extern NSString * const VEFilmSpeechDidChangeNotification;

/* The speech of one project: has it recognized in the background, and keeps
 * the transcript of the film up to date with every edit. */
@interface VEFilmSpeech : NSObject

/* Does not keep the document, which has to send -stop before it goes. */
- (instancetype)initWithDocument:(VideoDocument *)document;

/* Another project, or files that were found again: goes on with what was
 * asked for earlier. */
- (void)update;
- (void)stop;

/* The words of the film as it is now. */
- (VETranscript *)transcript;
/* What was recognized in the media, wherever it is used; nil when nothing
 * was. */
- (VESpeech *)speechOfAsset:(VEMediaAsset *)asset;

/* Whether a text is said in the media, however the film uses it. */
- (BOOL)isText:(NSString *)text saidInAsset:(VEMediaAsset *)asset;

/* The microphone of a recording that has just come into the film, unless the
 * user turned that off in the preferences. */
- (void)recordingDidArrive:(VEMediaAsset *)voice;
/* Because the user asked for it. */
- (void)recognizeAssets:(NSArray<VEMediaAsset *> *)assets;
/* Recognizes files anew that are complete, with the model and the language that
 * are chosen now. Their words stay until all of the new ones are there. */
- (void)recognizeAssetsAgain:(NSArray<VEMediaAsset *> *)assets;
- (void)cancel;

/* The media that is heard in the film and whose words are not known yet, the
 * longest in the film first. */
- (NSArray<VEMediaAsset *> *)assetsToRecognize;

/* What is being recognized or waits for its turn, and what failed. */
- (NSArray<VEMediaAsset *> *)assetsAtWork;
- (NSArray<VEMediaAsset *> *)failedAssets;

/* Whether the computer is needed for something more important than
 * recognizing speech: a film that plays, an export or a recording. */
+ (BOOL)isComputerBusy;

/* The media that is heard in the film and of which not everything was
 * recognized. What is said there is not in the transcript. */
- (NSArray<VEMediaAsset *> *)assetsNotKnown;

@end
