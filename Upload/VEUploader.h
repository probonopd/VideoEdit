/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEUploadAccount;
@class VEUploadHTTP;
@class VEUploadMetadata;
@class VEUploadStore;

/* One film on its way to YouTube, written down so that it can go on after
 * the connection was lost or the application was quit. Holds no token; the
 * session address is a key to this one upload, so the file is private. */
@interface VEUploadJob : NSObject

@property (nonatomic, copy) NSString *path;
/* Of the file when the upload began; a file that changed is not continued. */
@property (nonatomic, assign) unsigned long long size;
@property (nonatomic, retain) NSDate *modified;
@property (nonatomic, retain) VEUploadMetadata *metadata;
/* A picture (JPEG) and subtitles (SubRip) that go with it, or nil. */
@property (nonatomic, copy) NSString *thumbnailPath;
@property (nonatomic, copy) NSString *captionsPath;
/* Of the captions, as BCP-47: "en", "de". */
@property (nonatomic, copy) NSString *captionsLanguage;
/* The film was exported only for this upload and goes when it is over. */
@property (nonatomic, assign) BOOL removesFileWhenDone;

/* Set while it runs. */
@property (nonatomic, copy) NSString *sessionURL;
@property (nonatomic, retain) NSDate *sessionOpened;
@property (nonatomic, copy) NSString *videoID;

/* Size and date are read from the file. Nil when it is not there. */
+ (instancetype)jobWithFile:(NSString *)path
                   metadata:(VEUploadMetadata *)metadata;

/* The one that was not finished, or nil. */
+ (instancetype)pendingJobInStore:(VEUploadStore *)store;
- (BOOL)saveInStore:(VEUploadStore *)store error:(NSError **)error;
/* Forgets it and removes the files that were made only for it. */
- (void)discardFromStore:(VEUploadStore *)store;

/* Nil when the file is the one the upload began with. */
- (NSError *)problemWithFile;

@end

typedef NS_ENUM(NSInteger, VEUploaderPhase)
{
  VEUploaderPhaseStarting = 0,
  VEUploaderPhaseSending,
  /* The connection is gone or YouTube is busy; it tries again by itself. */
  VEUploaderPhaseWaiting,
  VEUploaderPhaseThumbnail,
  VEUploaderPhaseCaptions,
  VEUploaderPhaseOver
};

/* What came of an upload. */
@interface VEUploadResult : NSObject
@property (nonatomic, copy) NSString *videoID;
@property (nonatomic, copy) NSString *link;
/* "private", "unlisted" or "public", as YouTube has set it. */
@property (nonatomic, copy) NSString *privacyStatus;
/* The film is up, but these did not work: errors with their sentences. */
@property (nonatomic, retain) NSArray *warnings;
@end

/* Sends the file of a job in pieces and goes on where it stopped. One
 * thread, started by -start; everything else on the main thread. */
@interface VEUploader : NSObject

- (instancetype)initWithJob:(VEUploadJob *)job
                    account:(VEUploadAccount *)account
                      store:(VEUploadStore *)store;

/* 8 MiB; a multiple of 256 KiB. */
@property (nonatomic, assign) unsigned long long pieceSize;
/* Tests shorten the pauses between tries with a factor below 1. */
@property (nonatomic, assign) double pauseScale;

/* On the main thread, a few times a second at most. */
@property (nonatomic, copy) void (^changeHandler)(void);
/* Exactly once, on the main thread. A cancelled upload ends with
 * VEUploadErrorCancelled and is forgotten; after any other error the job
 * stays in the store and can be continued. */
@property (nonatomic, copy) void (^completionHandler)(VEUploadResult *result,
                                                      NSError *error);

@property (readonly) VEUploaderPhase phase;
@property (readonly) unsigned long long bytesSent;
@property (readonly) unsigned long long bytesTotal;
/* Negative while it cannot be told. */
@property (readonly) NSTimeInterval secondsRemaining;
/* Why it is waiting, while it does. */
@property (readonly) NSError *waitingFor;
@property (readonly) BOOL isRunning;

- (void)start;
- (void)cancel;

/* Blocking. What YouTube says about a video after the upload:
 * uploadStatus, processingStatus, privacyStatus, failureReason,
 * rejectionReason, as far as they are known. */
+ (NSDictionary *)stateOfVideo:(NSString *)videoID
                       account:(VEUploadAccount *)account
                          http:(VEUploadHTTP *)http
                         error:(NSError **)error;
/* The state in a sentence, and whether it will not change any more. */
+ (NSString *)sentenceForState:(NSDictionary *)state final:(BOOL *)final;

@end
