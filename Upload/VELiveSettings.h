/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* How a live stream is encoded: picture size, frame rate and bitrate, as
 * YouTube asks for them (DESIGN.md, "Live streaming", has the table and
 * the day it was read). */
@interface VELiveQuality : NSObject

/* From the lightest to the heaviest. */
+ (NSArray<VELiveQuality *> *)allQualities;
+ (instancetype)qualityWithID:(NSString *)identifier;
/* What is offered first on this computer for a recording at that frame
 * rate: by the number of its processors, never above what worked the last
 * time, and low as long as nothing is known about the connection. */
+ (instancetype)suggestedQualityForRate:(int)framesPerSecond;
/* Why that one, as a sentence for the user. */
+ (NSString *)reasonForSuggestionAtRate:(int)framesPerSecond;
/* Remembers how a stream went, for the next suggestion. */
+ (void)noteQuality:(VELiveQuality *)quality keptUp:(BOOL)keptUp;

/* "720p30-4", kept in the defaults. */
@property (nonatomic, readonly) NSString *identifier;
@property (nonatomic, readonly) int width;
@property (nonatomic, readonly) int height;
@property (nonatomic, readonly) int framesPerSecond;
/* Of the picture, in kbit/s. */
@property (nonatomic, readonly) int bitrate;
/* "1080p, 30 fps, 14 Mbit/s" */
- (NSString *)label;
/* What the connection has to carry upwards, in Mbit/s: picture and sound
 * and a fifth more. */
- (double)neededUpload;
/* What YouTube is told about the stream: "1080p", "30fps". */
- (NSString *)resolutionName;
- (NSString *)frameRateName;

@end

/* Where a stream is sent: the address of the server and the stream key,
 * which is a secret like a password. */
@interface VELiveTarget : NSObject

+ (instancetype)targetWithServer:(NSString *)server key:(NSString *)key;

@property (nonatomic, readonly) NSString *server;
@property (nonatomic, readonly) NSString *key;

/* Nil when the address can be used, else a sentence. It has to be
 * rtmps://; rtmp:// without encryption is taken only for this computer
 * itself (127.0.0.1, localhost), where nothing leaves the machine. */
+ (NSString *)problemWithServer:(NSString *)server;
/* A key is one word without spaces. */
+ (NSString *)problemWithKey:(NSString *)key;
- (BOOL)isEncrypted;

@end
