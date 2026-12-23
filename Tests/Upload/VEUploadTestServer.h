/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEUploadAccount.h"
#import "VEUploadEndpoints.h"
#import "VEUploadErrors.h"
#import "VEUploadHTTP.h"
#import "VEUploadMetadata.h"
#import "VEUploadStore.h"
#import "VEUploader.h"

/* standin.py as a child of the test: Google and YouTube on 127.0.0.1. */
@interface VEUploadTestServer : NSObject
{
  NSTask *_task;
  NSPipe *_input;
  int _port;
  VEUploadEndpoints *_endpoints;
}

+ (instancetype)startedServer;
@property (nonatomic, readonly) int port;
@property (nonatomic, readonly) VEUploadEndpoints *endpoints;
/* Changes how it behaves, see standin.py. */
- (void)control:(NSDictionary *)changes;
/* What it has seen. */
- (NSDictionary *)state;
- (void)stop;

@end

/* rtmpgate.py as a child of the test: the server that takes a live stream,
 * on 127.0.0.1, with TLS and a certificate of its own when asked. */
@interface VELiveTestGate : NSObject
{
  NSTask *_task;
  NSPipe *_input;
  int _port;
  NSString *_directory;
  NSString *_certificate;
}

+ (instancetype)gateWithKey:(NSString *)key
                  directory:(NSString *)directory
                        tls:(BOOL)tls;
@property (nonatomic, readonly) int port;
/* rtmp://127.0.0.1:<port>/live2, or rtmps://localhost:... with TLS. */
@property (nonatomic, readonly) NSString *server;
/* The certificate it shows, which nobody but a test believes. */
@property (nonatomic, readonly) NSString *certificate;
/* stall, resume, cut, refuse, accept. */
- (void)command:(NSString *)word;
/* What it wrote into gate.json: the connections. */
- (NSArray<NSDictionary *> *)connections;
/* The files it received, in their order. */
- (NSArray<NSString *> *)files;
- (void)stop;

@end

/* Runs the main run loop until the condition holds; NO after the time. */
BOOL VEUploadTestWait(NSTimeInterval seconds, BOOL (^condition)(void));

/* A new empty private folder. */
VEUploadStore *VEUploadTestStore(void);

/* 0700, 0600 ... of a file. */
int VEUploadTestMode(NSString *path);

/* Sets a client ID for this process only. */
void VEUploadTestSetClient(NSString *clientID);

/* Signs in at the stand-in, which plays the browser too. */
NSError *VEUploadTestSignIn(VEUploadAccount *account, NSArray *scopes);

/* A file of that many bytes that do not repeat. */
NSString *VEUploadTestFilm(NSString *directory, NSUInteger bytes);

NSString *VEUploadTestHex(NSData *data);
