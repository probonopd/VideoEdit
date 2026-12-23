/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The addresses of Google that the upload talks to. An object and not
 * constants so that tests can hand in another one; the application itself
 * can only make +googleEndpoints. Nothing here is read from the
 * environment or the defaults. */
@interface VEUploadEndpoints : NSObject

+ (instancetype)googleEndpoints;

#ifdef VE_UPLOAD_TEST_HOOK
/* The stand-in server of the tests, plain http on 127.0.0.1. */
+ (instancetype)endpointsForStandInOnPort:(int)port;
#endif

@property (nonatomic, readonly) NSString *authorizationURL;
@property (nonatomic, readonly) NSString *tokenURL;
@property (nonatomic, readonly) NSString *revocationURL;
/* Without a slash at the end: <api>/channels, <upload>/videos. */
@property (nonatomic, readonly) NSString *apiBase;
@property (nonatomic, readonly) NSString *uploadBase;
/* Where the link to a finished video begins. */
@property (nonatomic, readonly) NSString *watchBase;
@property (nonatomic, readonly) BOOL isStandIn;

/* Whether a request may go to this address at all: https, and for the
 * session address that the service names itself, a host of Google. */
- (BOOL)allowsURL:(NSString *)url;

@end
