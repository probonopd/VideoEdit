/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEBuildOptions.h"
#import "VEUploadEndpoints.h"

@interface VEUploadEndpoints ()
@property (nonatomic, copy) NSString *authorizationURL;
@property (nonatomic, copy) NSString *tokenURL;
@property (nonatomic, copy) NSString *revocationURL;
@property (nonatomic, copy) NSString *apiBase;
@property (nonatomic, copy) NSString *uploadBase;
@property (nonatomic, copy) NSString *watchBase;
@property (nonatomic, copy) NSString *standInPrefix;
@end

@implementation VEUploadEndpoints

+ (instancetype)googleEndpoints
{
  VEUploadEndpoints *endpoints = [[[self alloc] init] autorelease];
  endpoints.authorizationURL = @"https://accounts.google.com/o/oauth2/v2/auth";
  endpoints.tokenURL = @"https://oauth2.googleapis.com/token";
  endpoints.revocationURL = @"https://oauth2.googleapis.com/revoke";
  endpoints.apiBase = @"https://www.googleapis.com/youtube/v3";
  endpoints.uploadBase = @"https://www.googleapis.com/upload/youtube/v3";
  endpoints.watchBase = @"https://youtu.be/";
  return endpoints;
}

#ifdef VE_UPLOAD_TEST_HOOK
+ (instancetype)endpointsForStandInOnPort:(int)port
{
  NSString *base = [NSString stringWithFormat: @"http://127.0.0.1:%d", port];
  VEUploadEndpoints *endpoints = [[[self alloc] init] autorelease];
  endpoints.standInPrefix = [base stringByAppendingString: @"/"];
  endpoints.authorizationURL =
    [base stringByAppendingString: @"/o/oauth2/v2/auth"];
  endpoints.tokenURL = [base stringByAppendingString: @"/token"];
  endpoints.revocationURL = [base stringByAppendingString: @"/revoke"];
  endpoints.apiBase = [base stringByAppendingString: @"/youtube/v3"];
  endpoints.uploadBase = [base stringByAppendingString: @"/upload/youtube/v3"];
  endpoints.watchBase = [base stringByAppendingString: @"/watch/"];
  return endpoints;
}
#endif

- (void)dealloc
{
  [_authorizationURL release];
  [_tokenURL release];
  [_revocationURL release];
  [_apiBase release];
  [_uploadBase release];
  [_watchBase release];
  [_standInPrefix release];
  [super dealloc];
}

- (BOOL)isStandIn
{
  return _standInPrefix != nil;
}

- (BOOL)allowsURL:(NSString *)url
{
  if (_standInPrefix != nil)
    return [url hasPrefix: _standInPrefix];
  if (![url hasPrefix: @"https://"])
    return NO;
  /* The host: up to the first slash, without a port, and never with a
   * user name in front, which could hide another host. */
  NSString *rest = [url substringFromIndex: 8];
  NSRange slash = [rest rangeOfString: @"/"];
  NSString *host = slash.location == NSNotFound
    ? rest : [rest substringToIndex: slash.location];
  if ([host rangeOfString: @"@"].location != NSNotFound)
    return NO;
  NSRange colon = [host rangeOfString: @":"];
  if (colon.location != NSNotFound)
    host = [host substringToIndex: colon.location];
  host = [host lowercaseString];
  return [host isEqualToString: @"accounts.google.com"]
    || [host isEqualToString: @"googleapis.com"]
    || [host hasSuffix: @".googleapis.com"];
}

@end
