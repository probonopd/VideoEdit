/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* On the main thread, for progress and every change of state. */
extern NSString * const VESpeechModelFetcherDidChangeNotification;

/* Fetches a model for recognizing speech from the network. Only ever does so
 * because the user pressed a button that names the size. */
@interface VESpeechModelFetcher : NSObject

+ (instancetype)sharedFetcher;

- (void)fetchModelID:(NSString *)modelID;
- (void)cancel;

/* The one that is being fetched, or nil. */
@property (nonatomic, readonly, copy) NSString *modelID;
/* 0 to 1. */
@property (nonatomic, readonly) double progress;
/* Why the last one failed, in the user's language. */
@property (nonatomic, readonly, retain) NSError *error;

/* A size as the user reads it: "488 MB". */
+ (NSString *)textOfSize:(unsigned long long)bytes;

@end
