/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@protocol VESpeechService;

typedef NS_ENUM(NSInteger, VESpeechState)
{
  VESpeechStateNone = 0,       // nobody asked for it
  VESpeechStateNoService,      // asked for, but nothing here can do it
  VESpeechStateNoModel,        // asked for, but a model has to be fetched
  VESpeechStateWaiting,        // its turn has not come
  VESpeechStatePaused,         // while something else needs the computer
  VESpeechStateRunning,
  VESpeechStateComplete,
  VESpeechStateFailed
};

/* On the main thread, for more words, progress and every change of state. The
 * paths of the files are in the user info under "files". */
extern NSString * const VESpeechQueueDidChangeNotification;

/* Recognizes the speech of files in the background, one after the other, and
 * puts what it finds into the VESpeechStore bit by bit. Main thread only.
 *
 * It gives way: while a film plays or is exported, and while something is
 * recorded, it stands still. What was asked for and is not finished goes on
 * when its owner asks again, also after a restart. */
@interface VESpeechQueue : NSObject

+ (instancetype)sharedQueue;

/* The recognizer of VideoEdit, unless a test says otherwise. */
@property (nonatomic, retain) id<VESpeechService> service;

/* Asked twice a second while there is work: whether the computer is needed
 * for something more important. */
@property (nonatomic, copy) BOOL (^isBusy)(void);

/* Asks for the words of a file of this length in seconds. An owner, such as
 * a project, is not kept and has to say that it goes. Does nothing for a
 * file that is complete. */
- (void)recognizeFile:(NSString *)path length:(double)seconds
           vocabulary:(NSArray<NSString *> *)vocabulary forOwner:(id)owner;
/* The same for one that is complete: begins from nothing. The words that there
 * are stay in use until it is done, and for good when it is cancelled. */
- (void)recognizeFileAgain:(NSString *)path length:(double)seconds
                vocabulary:(NSArray<NSString *> *)vocabulary
                  forOwner:(id)owner;
/* Goes on with a file when it was asked for earlier. */
- (void)resumeFile:(NSString *)path length:(double)seconds
        vocabulary:(NSArray<NSString *> *)vocabulary forOwner:(id)owner;
/* The owner goes; what only it has asked for stops, but is not forgotten. */
- (void)removeOwner:(id)owner;
/* The user does not want it; what was recognized stays. */
- (void)cancelFile:(NSString *)path;
/* A model was installed, or another one was chosen. */
- (void)lookAgain;

- (VESpeechState)stateOfFile:(NSString *)path;
/* 0 to 1. */
- (double)progressOfFile:(NSString *)path;
/* In the user's language. */
- (NSError *)errorOfFile:(NSString *)path;

/* The model that is used: the one that the user chose, or the one that suits
 * the computer, or the largest that is installed. Nil without any. */
- (NSString *)modelID;
/* What this model and language would have to fetch: nil when one is there. */
- (NSString *)modelIDToFetch;

@end
