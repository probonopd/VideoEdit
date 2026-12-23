/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEUploadEndpoints;

@interface VEUploadRequest : NSObject

+ (instancetype)requestWithMethod:(NSString *)method URL:(NSString *)url;

@property (nonatomic, copy) NSString *method;
@property (nonatomic, copy) NSString *URL;
/* Name to value. A token belongs here and nowhere else. */
@property (nonatomic, retain) NSMutableDictionary *headers;
/* Either a body in memory (small: JSON, a form) ... */
@property (nonatomic, retain) NSData *body;
/* ... or a part of a file, which is read while it is sent. */
@property (nonatomic, copy) NSString *bodyFile;
@property (nonatomic, assign) unsigned long long bodyOffset;
@property (nonatomic, assign) unsigned long long bodyLength;
/* A request without a body that still says Content-Length: 0. */
@property (nonatomic, assign) BOOL emptyBody;
/* Seconds for the whole request; 0 for none (a piece of a film). */
@property (nonatomic, assign) NSTimeInterval timeout;
/* Bytes of the body sent so far; called on the thread of the request. */
@property (nonatomic, copy) void (^progress)(unsigned long long sent);

- (void)setFormBody:(NSDictionary *)fields;
- (void)setJSONBody:(id)object;

@end

@interface VEUploadResponse : NSObject

@property (nonatomic, assign) NSInteger status;
/* Names in lower case. */
@property (nonatomic, retain) NSDictionary *headers;
@property (nonatomic, retain) NSData *body;

/* The body as a dictionary, or nil. */
- (NSDictionary *)JSON;

@end

/* Requests over libcurl, one after the other, each blocking its thread.
 * The certificate of the other side is always checked; there is no way to
 * turn that off. Redirects are never followed. */
@interface VEUploadHTTP : NSObject

- (instancetype)initWithEndpoints:(VEUploadEndpoints *)endpoints;

/* Nil with an error of VEUploadErrorDomain when no answer came. An answer
 * with any status is an answer. */
- (VEUploadResponse *)send:(VEUploadRequest *)request error:(NSError **)error;

/* From any thread: the request that runs ends with VEUploadErrorCancelled,
 * and so does every later one. */
- (void)cancel;
@property (readonly) BOOL isCancelled;

+ (NSString *)percentEncode:(NSString *)string;

@end
