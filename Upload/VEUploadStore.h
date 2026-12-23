/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The folder in which the upload keeps what only the user may read: the
 * sign-in and an upload that is not finished. The folder is 0700, every
 * file 0600 from the moment it exists. */
@interface VEUploadStore : NSObject

/* <Application Support>/VideoEdit/Upload of the user. */
+ (instancetype)userStore;
- (instancetype)initWithDirectory:(NSString *)directory;

@property (nonatomic, readonly) NSString *directory;

/* Makes the folder, for the user alone. */
- (BOOL)prepare:(NSError **)error;
- (NSString *)pathOfFileNamed:(NSString *)name;
- (NSDictionary *)plistNamed:(NSString *)name;
- (BOOL)writePlist:(NSDictionary *)plist
             named:(NSString *)name
             error:(NSError **)error;
- (void)removeFileNamed:(NSString *)name;

@end

/* The client ID of the user's own Google Cloud project, without which
 * Google lets nobody in. VideoEdit ships none (see DESIGN.md). */
@interface VEUploadClient : NSObject

@property (nonatomic, copy) NSString *clientID;
/* May be nil: Google hands one out with a desktop client and says itself
 * that it is no secret; it is sent when it is there. */
@property (nonatomic, copy) NSString *clientSecret;

/* What Preferences hold, else Library/VideoEdit/Upload/client.json of a
 * GNUstep domain, else nil. */
+ (instancetype)currentClientInStore:(VEUploadStore *)store;

/* The file that the Google Cloud console offers for download. */
+ (instancetype)clientFromJSONFile:(NSString *)path error:(NSError **)error;

/* Nil when it looks like one, else a sentence that says what is wrong. */
+ (NSString *)problemWithClientID:(NSString *)clientID;

/* An empty or nil ID forgets it. */
+ (BOOL)saveClientID:(NSString *)clientID
              secret:(NSString *)secret
             inStore:(VEUploadStore *)store
               error:(NSError **)error;

@end

/* PKCE and other things that need chance or SHA-256. */
@interface VEUploadSecrets : NSObject

/* 43 characters of the URL-safe alphabet from 32 bytes of the kernel. */
+ (NSString *)randomToken;
+ (NSData *)sha256:(NSData *)data;
+ (NSString *)base64URL:(NSData *)data;
/* BASE64URL(SHA256(verifier)), the S256 challenge. */
+ (NSString *)challengeForVerifier:(NSString *)verifier;

@end
