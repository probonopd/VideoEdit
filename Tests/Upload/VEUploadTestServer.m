/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUploadTestServer.h"
#import "NSTask+VELaunch.h"
#include <sys/stat.h>
#include <unistd.h>

@implementation VEUploadTestServer

+ (instancetype)startedServer
{
  VEUploadTestServer *server = [[[self alloc] init] autorelease];
  [server start];
  return server;
}

- (void)start
{
  _task = [[NSTask alloc] init];
  _input = [[NSPipe pipe] retain];
  NSPipe *output = [NSPipe pipe];
  [_task setLaunchPath: @"/usr/bin/env"];
  /* Also for the tests of the panels, one directory further. */
  NSString *script = [[NSFileManager defaultManager]
    fileExistsAtPath: @"standin.py"] ? @"standin.py" : @"../Upload/standin.py";
  [_task setArguments: [@[ @"python3", script ] arrayByAddingObjectsFromArray: getenv("STANDIN_TRACE") ? @[ @"--trace" ] : @[]]];
  [_task setStandardInput: _input];
  [_task setStandardOutput: output];
  [_task launchRegistered];
  NSMutableString *line = [NSMutableString string];
  while ([line rangeOfString: @"\n"].location == NSNotFound)
    {
      NSData *data = [[output fileHandleForReading] availableData];
      if ([data length] == 0)
        [NSException raise: NSInternalInconsistencyException
                    format: @"standin.py did not start"];
      [line appendString: [[[NSString alloc] initWithData: data
        encoding: NSUTF8StringEncoding] autorelease]];
    }
  _port = [[line substringFromIndex: 5] intValue];
  _endpoints = [[VEUploadEndpoints endpointsForStandInOnPort: _port] retain];
}

- (void)dealloc
{
  [self stop];
  [_endpoints release];
  [super dealloc];
}

- (void)stop
{
  if (_task == nil)
    return;
  [[_input fileHandleForWriting] closeFile];
  [_task terminate];
  [_task waitUntilExit];
  [_task release];
  _task = nil;
  [_input release];
  _input = nil;
}

- (int)port
{
  return _port;
}

- (VEUploadEndpoints *)endpoints
{
  return _endpoints;
}

- (VEUploadResponse *)send:(VEUploadRequest *)request
{
  VEUploadHTTP *http =
    [[[VEUploadHTTP alloc] initWithEndpoints: _endpoints] autorelease];
  NSError *error = nil;
  VEUploadResponse *response = [http send: request error: &error];
  if (response == nil || response.status != 200)
    [NSException raise: NSInternalInconsistencyException
                format: @"the stand-in does not answer: %@", error];
  return response;
}

- (void)control:(NSDictionary *)changes
{
  VEUploadRequest *request = [VEUploadRequest requestWithMethod: @"POST"
    URL: [NSString stringWithFormat: @"http://127.0.0.1:%d/_control", _port]];
  [request setJSONBody: changes];
  [self send: request];
}

- (NSDictionary *)state
{
  return [[self send: [VEUploadRequest requestWithMethod: @"GET"
    URL: [NSString stringWithFormat: @"http://127.0.0.1:%d/_state", _port]]]
           JSON];
}

@end

@implementation VELiveTestGate

+ (instancetype)gateWithKey:(NSString *)key
                  directory:(NSString *)directory
                        tls:(BOOL)tls
{
  VELiveTestGate *gate = [[[self alloc] init] autorelease];
  [gate startWithKey: key directory: directory tls: tls];
  return gate;
}

- (void)startWithKey:(NSString *)key
           directory:(NSString *)directory
                 tls:(BOOL)tls
{
  _directory = [directory copy];
  [[NSFileManager defaultManager] createDirectoryAtPath: directory
    withIntermediateDirectories: YES attributes: nil error: NULL];
  NSString *script = [[NSFileManager defaultManager]
    fileExistsAtPath: @"rtmpgate.py"] ? @"rtmpgate.py"
                                      : @"../Upload/rtmpgate.py";
  NSMutableArray *arguments = [NSMutableArray arrayWithObjects:
    @"python3", script, @"--dir", directory, @"--key", key, nil];
  if (tls)
    {
      _certificate = [[directory stringByAppendingPathComponent:
                                   @"gate-cert.pem"] retain];
      NSString *secret =
        [directory stringByAppendingPathComponent: @"gate-key.pem"];
      NSTask *openssl = [[[NSTask alloc] init] autorelease];
      [openssl setLaunchPath: @"/usr/bin/env"];
      [openssl setArguments: @[ @"openssl", @"req", @"-x509", @"-newkey",
        @"rsa:2048", @"-nodes", @"-days", @"2", @"-subj", @"/CN=localhost",
        @"-addext", @"subjectAltName=DNS:localhost",
        @"-keyout", secret, @"-out", _certificate ]];
      [openssl setStandardError: [NSFileHandle fileHandleWithNullDevice]];
      [openssl launchRegistered];
      [openssl waitUntilExit];
      if ([openssl terminationStatus] != 0)
        [NSException raise: NSInternalInconsistencyException
                    format: @"openssl made no certificate"];
      [arguments addObjectsFromArray: @[ @"--cert", _certificate,
                                         @"--certkey", secret ]];
    }
  _task = [[NSTask alloc] init];
  _input = [[NSPipe pipe] retain];
  NSPipe *output = [NSPipe pipe];
  [_task setLaunchPath: @"/usr/bin/env"];
  [_task setArguments: arguments];
  [_task setStandardInput: _input];
  [_task setStandardOutput: output];
  [_task launchRegistered];
  NSMutableString *line = [NSMutableString string];
  while ([line rangeOfString: @"\n"].location == NSNotFound)
    {
      NSData *data = [[output fileHandleForReading] availableData];
      if ([data length] == 0)
        [NSException raise: NSInternalInconsistencyException
                    format: @"rtmpgate.py did not start"];
      [line appendString: [[[NSString alloc] initWithData: data
        encoding: NSUTF8StringEncoding] autorelease]];
    }
  _port = [[line substringFromIndex: 5] intValue];
}

- (void)dealloc
{
  [self stop];
  [_directory release];
  [_certificate release];
  [super dealloc];
}

- (int)port
{
  return _port;
}

- (NSString *)certificate
{
  return _certificate;
}

- (NSString *)server
{
  return _certificate != nil
    ? [NSString stringWithFormat: @"rtmps://localhost:%d/live2", _port]
    : [NSString stringWithFormat: @"rtmp://127.0.0.1:%d/live2", _port];
}

- (void)command:(NSString *)word
{
  [[_input fileHandleForWriting] writeData:
    [[word stringByAppendingString: @"\n"]
      dataUsingEncoding: NSUTF8StringEncoding]];
}

- (NSArray<NSDictionary *> *)connections
{
  NSData *data = [NSData dataWithContentsOfFile:
    [_directory stringByAppendingPathComponent: @"gate.json"]];
  if (data == nil)
    return @[];
  NSDictionary *state = [NSJSONSerialization JSONObjectWithData: data
                                                        options: 0
                                                          error: NULL];
  return [state objectForKey: @"connections"] ?: @[];
}

- (NSArray<NSString *> *)files
{
  NSMutableArray *files = [NSMutableArray array];
  for (NSDictionary *connection in [self connections])
    if ([[connection objectForKey: @"file"] isKindOfClass: [NSString class]])
      [files addObject: [connection objectForKey: @"file"]];
  return files;
}

- (void)stop
{
  if (_task == nil)
    return;
  [[_input fileHandleForWriting] closeFile];
  [_task terminate];
  [_task waitUntilExit];
  [_task release];
  _task = nil;
  [_input release];
  _input = nil;
}

@end

BOOL VEUploadTestWait(NSTimeInterval seconds, BOOL (^condition)(void))
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while (!condition())
    {
      if ([end timeIntervalSinceNow] <= 0.0)
        return NO;
      [[NSRunLoop currentRunLoop]
        runMode: NSDefaultRunLoopMode
        beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
    }
  return YES;
}

VEUploadStore *VEUploadTestStore(void)
{
  NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-upload-%d-%@", getpid(),
      [[NSProcessInfo processInfo] globallyUniqueString]]];
  return [[[VEUploadStore alloc] initWithDirectory: directory] autorelease];
}

int VEUploadTestMode(NSString *path)
{
  struct stat info;
  if (stat([path fileSystemRepresentation], &info) != 0)
    return -1;
  return (int)(info.st_mode & 0777);
}

void VEUploadTestSetClient(NSString *clientID)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *arguments = [NSMutableDictionary dictionaryWithDictionary:
    [defaults volatileDomainForName: NSArgumentDomain]];
  if (clientID == nil)
    [arguments removeObjectForKey: @"VEUploadClientID"];
  else
    [arguments setObject: clientID forKey: @"VEUploadClientID"];
  [defaults removeVolatileDomainForName: NSArgumentDomain];
  [defaults setVolatileDomain: arguments forName: NSArgumentDomain];
}

NSError *VEUploadTestSignIn(VEUploadAccount *account, NSArray *scopes)
{
  __block BOOL done = NO;
  __block NSError *result = nil;
  VEUploadEndpoints *endpoints = account.endpoints;
  [account signInWithScopes: scopes opener: ^(NSURL *url) {
    /* What a browser does with the address; the stand-in does the rest. */
    VEUploadHTTP *http =
      [[[VEUploadHTTP alloc] initWithEndpoints: endpoints] autorelease];
    [http send: [VEUploadRequest requestWithMethod: @"GET"
                                               URL: [url absoluteString]]
         error: NULL];
  } completion: ^(NSError *error) {
    result = [error retain];
    done = YES;
  }];
  if (!VEUploadTestWait(30.0, ^BOOL { return done; }))
    [NSException raise: NSInternalInconsistencyException
                format: @"the sign-in never ended"];
  return [result autorelease];
}

NSString *VEUploadTestFilm(NSString *directory, NSUInteger bytes)
{
  [[NSFileManager defaultManager] createDirectoryAtPath: directory
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  NSMutableData *data = [NSMutableData dataWithLength: bytes];
  unsigned char *p = [data mutableBytes];
  uint32_t x = 2463534242u;
  for (NSUInteger i = 0; i < bytes; i++)
    {
      x ^= x << 13;
      x ^= x >> 17;
      x ^= x << 5;
      p[i] = (unsigned char)x;
    }
  NSString *path = [directory stringByAppendingPathComponent:
    [NSString stringWithFormat: @"film-%@.mp4",
      [[NSProcessInfo processInfo] globallyUniqueString]]];
  if (![data writeToFile: path atomically: NO])
    [NSException raise: NSInternalInconsistencyException
                format: @"cannot write %@", path];
  return path;
}

NSString *VEUploadTestHex(NSData *data)
{
  NSMutableString *hex = [NSMutableString string];
  const unsigned char *p = [data bytes];
  for (NSUInteger i = 0; i < [data length]; i++)
    [hex appendFormat: @"%02x", p[i]];
  return hex;
}
