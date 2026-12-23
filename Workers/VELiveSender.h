/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEBuildOptions.h"
#if VE_UPLOAD

#import <Foundation/Foundation.h>

@class VECaptureFeed;
@class VELiveQuality;
@class VELiveTarget;
@class VEUploadStore;

typedef NS_ENUM(NSInteger, VELiveSenderState)
{
  VELiveSenderIdle = 0,
  /* FFmpeg runs, nothing has left yet. */
  VELiveSenderConnecting,
  VELiveSenderSending,
  /* FFmpeg ended or sends nothing; it is tried again by itself. */
  VELiveSenderInterrupted,
  /* It will not be tried again: the certificate of the server is wrong. */
  VELiveSenderGaveUp
};

/* Sends the copy of a recording (VECaptureFeed) as a live stream: an FFmpeg
 * of its own, which gives way to the one that records (nice), codes the
 * picture again at the constant bitrate the service asks for, and speaks
 * RTMPS. When it ends or the connection stands still it is started again,
 * for as long as the stream is wanted; the recording never notices.
 *
 * The stream key is a secret. FFmpeg reads it from a file that only the
 * user can read and that is gone when the stream ends; it is in no
 * argument (ps shows those to everybody), no log and no error text. */
@interface VELiveSender : NSObject

- (instancetype)initWithFeed:(VECaptureFeed *)feed
                     quality:(VELiveQuality *)quality
                      target:(VELiveTarget *)target
                       store:(VEUploadStore *)store;

/* A file of certificates to believe instead of the system's. Tests only:
 * the application never sets it. */
@property (nonatomic, copy) NSString *certificatesFile;

/* What FFmpeg is asked for. The key is not among it. */
+ (NSArray<NSString *> *)argumentsForFeed:(VECaptureFeed *)feed
                                  quality:(VELiveQuality *)quality
                                   server:(NSString *)server
                                  keyFile:(NSString *)keyFile
                         certificatesFile:(NSString *)certificates;

- (BOOL)start:(NSError **)error;
/* To be called a few times a second on the thread that started it: looks
 * after FFmpeg and starts it again when it has to. */
- (void)look;
/* Lets FFmpeg send what it has and end; removes the file with the key. */
- (void)stop;

@property (nonatomic, readonly) VELiveSenderState state;
/* Why it is interrupted or gave up, as a sentence; nil when all is well. */
@property (nonatomic, readonly) NSString *problem;
/* Whether the problem is one that trying again cannot cure. */
@property (nonatomic, readonly) BOOL hasGivenUp;

/* For how many seconds it has been sending without a break; 0 when it
 * does not send. */
@property (nonatomic, readonly) double sendingFor;

/* For the report at the end. */
@property (nonatomic, readonly) double secondsSending;
@property (nonatomic, readonly) double secondsInterrupted;
@property (nonatomic, readonly) int interruptions;
@property (nonatomic, readonly) unsigned long long bytesSent;
/* Pictures that FFmpeg left out because the computer was too slow. */
@property (nonatomic, readonly) int droppedFrames;
/* How fast it encodes: 1.0 keeps up. */
@property (nonatomic, readonly) double speed;

/* A sentence for what FFmpeg said last in its log. */
+ (NSString *)explanationOfLog:(NSString *)log isCertificate:(BOOL *)fatal;

@end

#endif
