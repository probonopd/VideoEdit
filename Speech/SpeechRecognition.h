/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Writes down what is said in a sound or video file, with the time of every
 * word. All of it happens on this computer: neither the sound nor the text
 * leaves it. The network is only used to fetch a model, and only when
 * -[SRModel downloadWithDelegate:] is called. See README.md.
 *
 * Every object is used on one thread, which has a run loop that runs: all
 * that is told to a delegate arrives through it, also while a menu, a panel
 * or a mouse is being tracked. Delegates are not retained; set them to nil
 * before they go away. Each of their methods may be left out.
 */

#import <Foundation/Foundation.h>

@class SRModel, SRRecognizer, SRDownload;

extern NSString * const SRErrorDomain;

/* The localized description of an error is an English sentence, which is
 * also the key for looking up its translation; SpeechTexts.strings lists
 * all of them. What a program said about it is under this key, for a log;
 * it may be missing. */
extern NSString * const SRErrorDetailKey;

typedef NS_ENUM(NSInteger, SRErrorCode)
{
  /* The helper is missing or does not work on this computer. */
  SRErrorNotAvailable = 1,
  /* The model is not installed or its file is damaged. */
  SRErrorNoModel,
  /* The file cannot be read or has no sound. */
  SRErrorUnreadableSound,
  SRErrorFailed,
  SRErrorCancelled,
  SRErrorDownload,
  SRErrorNoSpace,
  /* The file of the model was not made here, so it is not removed. */
  SRErrorNotOurs
};

#pragma mark - What was recognized

@interface SRWord : NSObject <NSCopying>
{
  NSString *_text;
  double _start, _end, _confidence;
}

- (instancetype)initWithText:(NSString *)text start:(double)start
                         end:(double)end confidence:(double)confidence;

/* As it is written, with the punctuation that touches it and without the
 * space before it. */
@property (nonatomic, readonly) NSString *text;
/* Seconds in the file. */
@property (nonatomic, readonly) double start;
@property (nonatomic, readonly) double end;
/* From 0 to 1. */
@property (nonatomic, readonly) double confidence;

- (NSDictionary *)plist;
/* nil when it is not one */
+ (instancetype)wordWithPlist:(id)plist;

@end

/* A sentence, or a part of one between two pauses. */
@interface SRSegment : NSObject <NSCopying>
{
  NSString *_text, *_language;
  NSArray *_words;
  double _start, _end;
}

- (instancetype)initWithText:(NSString *)text start:(double)start
                         end:(double)end language:(NSString *)language
                       words:(NSArray<SRWord *> *)words;

@property (nonatomic, readonly) NSString *text;
@property (nonatomic, readonly) double start;
@property (nonatomic, readonly) double end;
@property (nonatomic, readonly) NSArray<SRWord *> *words;
/* The code of its language, "de" */
@property (nonatomic, readonly) NSString *language;

- (NSDictionary *)plist;
+ (instancetype)segmentWithPlist:(id)plist;

@end

#pragma mark - Models

@protocol SRDownloadDelegate <NSObject>
@optional
- (void)download:(SRDownload *)download
    didAdvanceTo:(unsigned long long)bytes of:(unsigned long long)total;
/* Comes exactly once, never inside of a method that is called here. nil:
 * the model is installed and its checksum is right. */
- (void)downloadDidFinish:(SRDownload *)download error:(NSError *)error;
@end

/* What the recognition knows of languages: a file of 30 MB to 3 GB. The
 * larger ones make fewer mistakes and take longer. */
@interface SRModel : NSObject <NSCopying>
{
  const struct SRModelEntry *_entry;
}

+ (NSArray<SRModel *> *)allModels;
/* nil when there is none of that name */
+ (SRModel *)modelWithIdentifier:(NSString *)identifier;
/* The one to suggest on this computer, going by its processors and its
 * memory. */
+ (SRModel *)recommendedModel;

/* "base-q8_0", and what to call it */
@property (nonatomic, readonly) NSString *identifier;
@property (nonatomic, readonly) NSString *name;
/* Bytes of the file */
@property (nonatomic, readonly) unsigned long long size;
@property (nonatomic, readonly) BOOL isEnglishOnly;

/* Looked for each time: in the folder of the Whisper application, in the
 * application's own and in those of the system. */
@property (nonatomic, readonly) BOOL isInstalled;
/* nil when it is not installed */
@property (nonatomic, readonly) NSString *path;
/* Whether the Whisper application uses the same file. Say so before it is
 * removed. */
@property (nonatomic, readonly) BOOL isSharedWithWhisper;
/* Only files that this class has downloaded are ever removed. */
@property (nonatomic, readonly) BOOL canBeRemoved;

/* Begins at once, or goes on where an earlier download was interrupted.
 * Keep the result: when it goes away the delegate is told nothing more,
 * although the download goes on. */
- (SRDownload *)downloadWithDelegate:(id<SRDownloadDelegate>)delegate;
- (BOOL)remove:(NSError **)error;

/* Where models go when there is no folder of the Whisper application.
 * Preset: Speech Models in the folder of this application in the user's
 * Application Support folder. */
+ (NSString *)ownFolder;
+ (void)setOwnFolder:(NSString *)path;

@end

@interface SRDownload : NSObject
{
  SRModel *_model;
  id _transfer;
}

@property (nonatomic, readonly) SRModel *model;
@property (nonatomic, assign) id<SRDownloadDelegate> delegate;
/* What has arrived stays and is used by the next download. */
- (void)cancel;

@end

#pragma mark - Recognizing

@protocol SRRecognizerDelegate <NSObject>
@optional
- (void)recognizer:(SRRecognizer *)recognizer
  didRecognizeSegment:(SRSegment *)segment;

/* How much of the wanted sound is done, summed up over the ranges. It comes
 * after the segments of that sound and only at places where no word is cut,
 * so that another run can go on from exactly there. */
- (void)recognizer:(SRRecognizer *)recognizer
      didAdvanceTo:(double)secondsDone of:(double)seconds;

/* Only when no language was set, before the first segment. */
- (void)recognizer:(SRRecognizer *)recognizer
  didDetectLanguage:(NSString *)code confidence:(double)confidence;

/* Comes exactly once after a start that worked, never inside of a method
 * that is called here. nil: all was recognized. */
- (void)recognizerDidFinish:(SRRecognizer *)recognizer
                      error:(NSError *)error;
@end

/* Recognizes one file. The work is done by a program of its own, so that
 * its memory goes back at the end and a crash hurts nobody. That program
 * ends when this object, or the application, goes away. */
@interface SRRecognizer : NSObject
{
  SRModel *_model;
  NSString *_language;
  NSArray *_vocabulary, *_ranges;
  int _threads;
  BOOL _inBackground, _isPaused, _isEnding;
  id<SRRecognizerDelegate> _delegate;
  id _helper;
}

/* Whether the helper is there and works on this processor. */
+ (BOOL)isAvailable;
/* The codes of the languages that are known well enough to offer them. */
+ (NSArray<NSString *> *)languages;

/* Names the user has given the Whisper application to expect; they are
 * used in addition to -vocabulary. Empty when there are none. */
+ (NSArray<NSString *> *)systemVocabulary;

/* The folder with the helper. Preset: SpeechEngine among the resources of
 * the application. */
+ (NSString *)engineFolder;
+ (void)setEngineFolder:(NSString *)path;

- (instancetype)initWithModel:(SRModel *)model;

/* What is set applies to the next start. */

/* nil: it is found out from the sound */
@property (nonatomic, copy) NSString *language;
/* Names and words to expect, the most important ones first. */
@property (nonatomic, copy) NSArray<NSString *> *vocabulary;
/* Only these are recognized, each @[ start, length ] in seconds; nil: all */
@property (nonatomic, copy) NSArray<NSArray<NSNumber *> *> *ranges;
/* 0: a sensible part of the processors */
@property (nonatomic, assign) int threads;
/* YES unless set: everything else on the computer goes first. NO when the
 * user waits for it. */
@property (nonatomic, assign) BOOL inBackground;
@property (nonatomic, assign) id<SRRecognizerDelegate> delegate;

/* Any file that ffmpeg reads. NO when it cannot begin; nothing is told to
 * the delegate then. */
- (BOOL)startWithFile:(NSString *)path error:(NSError **)error;

/* Stops the work at once wherever it is. It keeps its memory. */
- (void)pause;
- (void)resume;
/* The delegate still gets its end, with SRErrorCancelled. */
- (void)cancel;

@property (nonatomic, readonly) BOOL isRunning;
@property (nonatomic, readonly) BOOL isPaused;

@end
