/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VELiveFeed;
@class VELivePlan;
@class VELiveSender;

/* What is told when a stream has ended. */
@interface VELiveReport : NSObject
@property (nonatomic, copy) NSString *headline;
@property (nonatomic, copy) NSString *text;
/* The page of the stream on YouTube; nil with a stream key. */
@property (nonatomic, copy) NSString *link;
@end

/* A live stream beside a recording, from the windows' side: makes the
 * broadcast on YouTube (or takes the stream key), connects and waits until
 * the server takes the stream before the recording begins, looks after the
 * sender while it runs, ends everything, and says how it went. The
 * recording never waits for any of this once it runs. Nothing here is
 * reachable for an AI assistant. */
@interface VELiveCoordinator : NSObject

+ (instancetype)sharedCoordinator;

/* Connects. `progress` gets sentences for the user on the main thread;
 * `completion` the feed that the recording has to be given, or nil with
 * the error: then nothing is on YouTube and nothing is sent. */
- (void)prepareWithPlan:(VELivePlan *)plan
                   size:(NSSize)size
                   rate:(int)framesPerSecond
               hasSound:(BOOL)hasSound
               progress:(void (^)(NSString *sentence))progress
             completion:(void (^)(VELiveFeed *feed,
                                  NSError *error))completion;
/* Gives up a stream that is being connected or that runs, without a
 * report: the recording did not begin. */
- (void)abandon;
/* The recording has ended: ends the stream and the broadcast in the
 * background; the completion gets the report on the main thread. */
- (void)finishWithCompletion:(void (^)(VELiveReport *report))completion;

/* From -prepare until the report. */
@property (nonatomic, readonly) BOOL isActive;
/* Whether the stream is being sent right now. */
@property (nonatomic, readonly) BOOL isLive;
/* A few words on the stream for the recording window; nil without one. */
- (NSString *)statusText;
@property (nonatomic, readonly) VELiveSender *sender;

/* Shows the report; with a link it offers to open the page. */
- (void)showReport:(VELiveReport *)report;

/* At the start of the application, at once: the key file and the pipes of
 * a stream that did not end properly are removed. */
- (void)clearLeftovers;

/* At the start of the application: a broadcast that was live when
 * VideoEdit ended without ending it is ended now, and the user is told. */
- (void)endBroadcastLeftBehind;

/* For tests: how long the server is waited for, 40 s unless set. */
@property (nonatomic, assign) NSTimeInterval patience;

@end
