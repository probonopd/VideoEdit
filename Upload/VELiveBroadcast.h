/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VELiveQuality;
@class VELiveTarget;
@class VEUploadAccount;
@class VEUploadHTTP;
@class VEUploadStore;

/* A live broadcast that VideoEdit made on YouTube, and the stream that
 * belongs to it. */
@interface VELiveEvent : NSObject
@property (nonatomic, copy) NSString *broadcastID;
@property (nonatomic, copy) NSString *streamID;
@property (nonatomic, copy) NSString *title;
/* Where the stream is sent; not kept anywhere. */
@property (nonatomic, retain) VELiveTarget *target;
/* The page on which it is watched. */
@property (nonatomic, copy) NSString *watchURL;
@end

/* YouTube's Live Streaming API, as far as a stream from VideoEdit needs it.
 * Everything blocks its thread; nothing here is for the main thread.
 *
 * A broadcast is made with the visibility the user chose, always said
 * aloud (YouTube would otherwise decide), without a monitor stream, and so
 * that it begins when the stream arrives and ends by itself about a minute
 * after the stream stops: if VideoEdit or the computer dies while live,
 * YouTube ends the broadcast without us. */
@interface VELiveBroadcast : NSObject

- (instancetype)initWithAccount:(VEUploadAccount *)account
                           http:(VEUploadHTTP *)http;

/* liveStreams.insert, liveBroadcasts.insert, liveBroadcasts.bind. What was
 * made is written into the store before anything else happens, so that it
 * can be ended after a crash. Nil with an error whose text says in plain
 * words what YouTube did not allow; nothing is left on YouTube then. */
- (VELiveEvent *)createWithTitle:(NSString *)title
                         privacy:(NSString *)privacy
                    madeForKids:(BOOL)madeForKids
                         quality:(VELiveQuality *)quality
                           error:(NSError **)error;

/* "ready", "active", "inactive" ... of the stream; nil with an error. */
- (NSString *)streamStatusOfEvent:(VELiveEvent *)event
                            error:(NSError **)error;
/* "ready", "live", "complete" ... of the broadcast; nil with an error. */
- (NSString *)lifeCycleOfEvent:(VELiveEvent *)event error:(NSError **)error;

/* Ends the broadcast (transition to complete), or removes one that never
 * went live, and removes the stream, which nothing else will use. YES when
 * nothing of it is live any more. */
- (BOOL)endEvent:(VELiveEvent *)event
         wasLive:(BOOL *)wasLive
           error:(NSError **)error;

/* What a crash left behind: the event that was written down and never
 * ended, or nil. */
+ (VELiveEvent *)eventLeftInStore:(VEUploadStore *)store;
+ (void)forgetEventInStore:(VEUploadStore *)store;

/* The error for an answer of the Live API that is not a success. */
+ (NSError *)errorForStatus:(NSInteger)status
                       body:(NSData *)body
                       date:(NSString *)date;

@end
