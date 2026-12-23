/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEUploadEndpoints;
@class VEUploadHTTP;
@class VEUploadRequest;
@class VEUploadResponse;
@class VEUploadStore;

/* May upload videos and set their thumbnail. */
extern NSString * const VEUploadScopeUpload;
/* May read the name of the channel and the state of a video. */
extern NSString * const VEUploadScopeRead;
/* May manage the account, which YouTube asks for captions. */
extern NSString * const VEUploadScopeCaptions;

/* Posted on the main thread when somebody signed in or out. */
extern NSString * const VEUploadAccountDidChangeNotification;

/* The YouTube channel that is signed in on this computer, and its tokens.
 * The refresh token is kept in the store, the access token in memory. */
@interface VEUploadAccount : NSObject

- (instancetype)initWithEndpoints:(VEUploadEndpoints *)endpoints
                            store:(VEUploadStore *)store;

@property (nonatomic, readonly) VEUploadEndpoints *endpoints;
@property (nonatomic, readonly) VEUploadStore *store;

@property (readonly) BOOL isSignedIn;
@property (readonly) NSString *channelTitle;
@property (readonly) NSString *channelID;
- (BOOL)hasScope:(NSString *)scope;

/* How long the browser is waited for; five minutes. */
@property (nonatomic, assign) NSTimeInterval signInTimeout;

/* Main thread. Opens 127.0.0.1 on a free port, has the opener show
 * Google's page (called on the main thread), waits for the browser to
 * come back, checks state, exchanges the code with its PKCE verifier and
 * reads the channel. The completion comes on the main thread, with nil
 * when a channel is signed in. Upload and Read are always asked for. */
- (void)signInWithScopes:(NSArray *)scopes
                  opener:(void (^)(NSURL *url))opener
              completion:(void (^)(NSError *error))completion;
@property (readonly) BOOL isSigningIn;
- (void)cancelSignIn;

/* Main thread. Has Google revoke the token and forgets it here in any
 * case. A warning says that Google could not be told. */
- (void)signOutWithCompletion:(void (^)(NSError *warning))completion;

/* Blocking, for worker threads. Sends the request with the access token,
 * which is renewed before when it is old and once more when the answer is
 * 401. */
- (VEUploadResponse *)sendAuthorized:(VEUploadRequest *)request
                                with:(VEUploadHTTP *)http
                               error:(NSError **)error;

/* Blocking. The name of the channel is not kept longer than the policies
 * allow: read it again before showing it. */
- (BOOL)refreshChannelWith:(VEUploadHTTP *)http error:(NSError **)error;

@end
