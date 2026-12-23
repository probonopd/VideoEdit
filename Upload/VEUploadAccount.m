/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUploadAccount.h"
#import "VEUploadEndpoints.h"
#import "VEUploadErrors.h"
#import "VEUploadHTTP.h"
#import "VEUploadLoopback.h"
#import "VEUploadStore.h"

NSString * const VEUploadScopeUpload =
  @"https://www.googleapis.com/auth/youtube.upload";
NSString * const VEUploadScopeRead =
  @"https://www.googleapis.com/auth/youtube.readonly";
NSString * const VEUploadScopeCaptions =
  @"https://www.googleapis.com/auth/youtube.force-ssl";
NSString * const VEUploadAccountDidChangeNotification =
  @"VEUploadAccountDidChangeNotification";

static NSString * const kAccountFile = @"account.plist";

@implementation VEUploadAccount
{
  NSLock *_lock;
  NSLock *_renewal;
  NSString *_refreshToken;
  NSArray *_scopes;
  NSString *_channelTitle;
  NSString *_channelID;
  NSString *_accessToken;
  NSDate *_accessExpiry;
  /* Of the sign-in that runs. */
  VEUploadLoopback *_loopback;
  VEUploadHTTP *_signInHTTP;
  BOOL _signingIn;
}

- (instancetype)initWithEndpoints:(VEUploadEndpoints *)endpoints
                            store:(VEUploadStore *)store
{
  self = [super init];
  if (self != nil)
    {
      _endpoints = [endpoints retain];
      _store = [store retain];
      _lock = [[NSLock alloc] init];
      _renewal = [[NSLock alloc] init];
      _signInTimeout = 300.0;
      NSDictionary *kept = [store plistNamed: kAccountFile];
      NSString *token = [kept objectForKey: @"refreshToken"];
      if ([token isKindOfClass: [NSString class]] && [token length] > 0)
        {
          _refreshToken = [token copy];
          _scopes = [[kept objectForKey: @"scopes"] copy];
          _channelTitle = [[kept objectForKey: @"channelTitle"] copy];
          _channelID = [[kept objectForKey: @"channelID"] copy];
        }
    }
  return self;
}

- (void)dealloc
{
  [_endpoints release];
  [_store release];
  [_lock release];
  [_renewal release];
  [_refreshToken release];
  [_scopes release];
  [_channelTitle release];
  [_channelID release];
  [_accessToken release];
  [_accessExpiry release];
  [_loopback release];
  [_signInHTTP release];
  [super dealloc];
}

#pragma mark - State

- (BOOL)isSignedIn
{
  [_lock lock];
  BOOL signedIn = _refreshToken != nil;
  [_lock unlock];
  return signedIn;
}

- (NSString *)channelTitle
{
  [_lock lock];
  NSString *title = [[_channelTitle retain] autorelease];
  [_lock unlock];
  return title;
}

- (NSString *)channelID
{
  [_lock lock];
  NSString *channel = [[_channelID retain] autorelease];
  [_lock unlock];
  return channel;
}

- (BOOL)hasScope:(NSString *)scope
{
  [_lock lock];
  BOOL has = [_scopes containsObject: scope];
  [_lock unlock];
  return has;
}

- (BOOL)isSigningIn
{
  [_lock lock];
  BOOL signingIn = _signingIn;
  [_lock unlock];
  return signingIn;
}

/* With the lock held. */
- (void)forget
{
  [_refreshToken release];
  _refreshToken = nil;
  [_scopes release];
  _scopes = nil;
  [_channelTitle release];
  _channelTitle = nil;
  [_channelID release];
  _channelID = nil;
  [_accessToken release];
  _accessToken = nil;
  [_accessExpiry release];
  _accessExpiry = nil;
  [_store removeFileNamed: kAccountFile];
}

- (void)announceChange
{
  VEUploadOnMain(^{
    [[NSNotificationCenter defaultCenter]
      postNotificationName: VEUploadAccountDidChangeNotification
                    object: self];
  });
}

/* With the lock held. */
- (BOOL)save:(NSError **)error
{
  NSMutableDictionary *plist = [NSMutableDictionary dictionary];
  [plist setObject: _refreshToken forKey: @"refreshToken"];
  [plist setObject: _scopes ?: @[] forKey: @"scopes"];
  if (_channelTitle != nil)
    [plist setObject: _channelTitle forKey: @"channelTitle"];
  if (_channelID != nil)
    [plist setObject: _channelID forKey: @"channelID"];
  [plist setObject: [NSDate date] forKey: @"channelRead"];
  return [_store writePlist: plist named: kAccountFile error: error];
}

#pragma mark - Tokens

- (void)addClient:(VEUploadClient *)client to:(NSMutableDictionary *)form
{
  [form setObject: client.clientID forKey: @"client_id"];
  if ([client.clientSecret length] > 0)
    [form setObject: client.clientSecret forKey: @"client_secret"];
}

/* Takes access token and its life from an answer of the token endpoint.
 * With the lock held. */
- (BOOL)takeAccessTokenFrom:(NSDictionary *)json
{
  NSString *token = [json objectForKey: @"access_token"];
  if (![token isKindOfClass: [NSString class]] || [token length] == 0)
    return NO;
  double life = [[json objectForKey: @"expires_in"] doubleValue];
  if (life <= 0.0)
    life = 300.0;
  [_accessToken release];
  _accessToken = [token copy];
  [_accessExpiry release];
  _accessExpiry = [[NSDate alloc] initWithTimeIntervalSinceNow: life];
  return YES;
}

/* A token that is good for another minute, renewed when it is not. The
 * state lock is never held while Google is asked, so the main thread can
 * always read who is signed in. */
- (NSString *)accessTokenWith:(VEUploadHTTP *)http error:(NSError **)error
{
  [_renewal lock];
  [_lock lock];
  NSString *refresh = [[_refreshToken retain] autorelease];
  NSString *token = nil;
  if (_accessToken != nil && [_accessExpiry timeIntervalSinceNow] > 60.0)
    token = [[_accessToken retain] autorelease];
  [_lock unlock];

  VEUploadClient *client = nil;
  if (refresh == nil)
    *error = VEUploadMakeError(VEUploadErrorNotSignedIn, nil);
  else if (token == nil
           && (client = [VEUploadClient currentClientInStore: _store]) == nil)
    *error = VEUploadMakeError(VEUploadErrorNoClientID, nil);
  else if (token == nil)
    {
      VEUploadRequest *request =
        [VEUploadRequest requestWithMethod: @"POST" URL: _endpoints.tokenURL];
      NSMutableDictionary *form = [NSMutableDictionary dictionary];
      [form setObject: @"refresh_token" forKey: @"grant_type"];
      [form setObject: refresh forKey: @"refresh_token"];
      [self addClient: client to: form];
      [request setFormBody: form];
      VEUploadResponse *response = [http send: request error: error];
      if (response != nil)
        {
          [_lock lock];
          /* Signed out, or signed in anew, while Google answered: the
           * answer belongs to a sign-in that is over. */
          if (![refresh isEqual: _refreshToken])
            *error = VEUploadMakeError(VEUploadErrorNotSignedIn, nil);
          else if (response.status == 200
              && [self takeAccessTokenFrom: [response JSON]])
            token = [[_accessToken retain] autorelease];
          else
            {
              *error = VEUploadErrorForAnswer(response.status, response.body,
                [response.headers objectForKey: @"date"]);
              /* Refused for good: there is nothing left to keep. */
              if ([*error code] == VEUploadErrorPermissionWithdrawn)
                {
                  [self forget];
                  [self announceChange];
                }
            }
          [_lock unlock];
        }
    }
  [_renewal unlock];
  return token;
}

- (VEUploadResponse *)sendAuthorized:(VEUploadRequest *)request
                                with:(VEUploadHTTP *)http
                               error:(NSError **)error
{
  NSError *ignored = nil;
  if (error == NULL)
    error = &ignored;
  for (int attempt = 0; attempt < 2; attempt++)
    {
      NSString *token = [self accessTokenWith: http error: error];
      if (token == nil)
        return nil;
      [request.headers setObject:
        [@"Bearer " stringByAppendingString: token] forKey: @"Authorization"];
      VEUploadResponse *response = [http send: request error: error];
      [request.headers removeObjectForKey: @"Authorization"];
      if (response == nil || response.status != 401)
        return response;
      /* Not for a missing channel, which is a 401 too. */
      NSError *meaning = VEUploadErrorForAnswer(401, response.body,
        [response.headers objectForKey: @"date"]);
      if (attempt == 1 || [meaning code] != VEUploadErrorPermissionWithdrawn)
        return response;
      [_lock lock];
      [_accessToken release];
      _accessToken = nil;
      [_lock unlock];
    }
  return nil;
}

- (BOOL)readChannelWith:(VEUploadHTTP *)http error:(NSError **)error
{
  VEUploadRequest *request = [VEUploadRequest requestWithMethod: @"GET"
    URL: [_endpoints.apiBase stringByAppendingString:
            @"/channels?part=snippet&mine=true"]];
  VEUploadResponse *response = [self sendAuthorized: request
                                               with: http
                                              error: error];
  if (response == nil)
    return NO;
  if (response.status != 200)
    {
      *error = VEUploadErrorForAnswer(response.status, response.body,
        [response.headers objectForKey: @"date"]);
      return NO;
    }
  NSArray *items = [[response JSON] objectForKey: @"items"];
  NSDictionary *channel = [items isKindOfClass: [NSArray class]]
    && [items count] > 0 ? [items objectAtIndex: 0] : nil;
  NSString *channelID = [channel isKindOfClass: [NSDictionary class]]
    ? [channel objectForKey: @"id"] : nil;
  id snippet = [channel isKindOfClass: [NSDictionary class]]
    ? [channel objectForKey: @"snippet"] : nil;
  NSString *title = [snippet isKindOfClass: [NSDictionary class]]
    ? [snippet objectForKey: @"title"] : nil;
  if (![channelID isKindOfClass: [NSString class]]
      || ![title isKindOfClass: [NSString class]])
    {
      *error = VEUploadMakeError(VEUploadErrorChannelMissing, nil);
      return NO;
    }
  [_lock lock];
  [_channelID release];
  _channelID = [channelID copy];
  [_channelTitle release];
  _channelTitle = [title copy];
  [_lock unlock];
  return YES;
}

- (BOOL)refreshChannelWith:(VEUploadHTTP *)http error:(NSError **)error
{
  NSError *ignored = nil;
  if (error == NULL)
    error = &ignored;
  if (![self readChannelWith: http error: error])
    return NO;
  [_lock lock];
  BOOL saved = _refreshToken == nil || [self save: error];
  [_lock unlock];
  [self announceChange];
  return saved;
}

/* Tells Google that a token is not wanted any more. Blocking. */
- (BOOL)revoke:(NSString *)token with:(VEUploadHTTP *)http
{
  VEUploadRequest *request =
    [VEUploadRequest requestWithMethod: @"POST"
                                   URL: _endpoints.revocationURL];
  /* In the body: an address ends up in logs along the way. */
  [request setFormBody: @{ @"token": token }];
  VEUploadResponse *response = [http send: request error: NULL];
  /* 400: it was not valid any more, which is what was wanted. */
  return response != nil
    && (response.status == 200 || response.status == 400);
}

#pragma mark - Sign in

- (void)signInWithScopes:(NSArray *)scopes
                  opener:(void (^)(NSURL *))opener
              completion:(void (^)(NSError *))completion
{
  [_lock lock];
  BOOL busy = _signingIn;
  if (!busy)
    {
      _signingIn = YES;
      [_loopback release];
      _loopback = [[VEUploadLoopback alloc] init];
      [_signInHTTP release];
      _signInHTTP = [[VEUploadHTTP alloc] initWithEndpoints: _endpoints];
    }
  [_lock unlock];
  if (busy)
    [NSException raise: NSInternalInconsistencyException
                format: @"a sign-in is already running"];

  NSMutableArray *all = [NSMutableArray arrayWithObjects:
    VEUploadScopeUpload, VEUploadScopeRead, nil];
  for (NSString *scope in scopes)
    if (![all containsObject: scope])
      [all addObject: scope];
  NSDictionary *work = @{ @"scopes": all,
                          @"opener": [[opener copy] autorelease],
                          @"completion": [[completion copy] autorelease] };
  [NSThread detachNewThreadSelector: @selector(signInThread:)
                           toTarget: self
                         withObject: work];
}

- (void)cancelSignIn
{
  [_lock lock];
  [_loopback cancel];
  [_signInHTTP cancel];
  [_lock unlock];
}

- (NSError *)signInWithScopes:(NSArray *)scopes
                       opener:(void (^)(NSURL *))opener
                     loopback:(VEUploadLoopback *)loopback
                         http:(VEUploadHTTP *)http
{
  NSError *error = nil;
  VEUploadClient *client = [VEUploadClient currentClientInStore: _store];
  if (client == nil)
    return VEUploadMakeError(VEUploadErrorNoClientID, nil);
  if (![loopback open])
    return VEUploadMakeError(VEUploadErrorSignInFailed,
                             @"127.0.0.1 cannot be listened on");

  NSString *verifier = [VEUploadSecrets randomToken];
  NSString *state = [VEUploadSecrets randomToken];
  NSDictionary *question = @{
    @"client_id": client.clientID,
    @"redirect_uri": [loopback redirectURI],
    @"response_type": @"code",
    @"scope": [scopes componentsJoinedByString: @" "],
    @"code_challenge": [VEUploadSecrets challengeForVerifier: verifier],
    @"code_challenge_method": @"S256",
    @"state": state,
    @"include_granted_scopes": @"true"
  };
  VEUploadRequest *encoder = [VEUploadRequest requestWithMethod: @"GET"
                                                            URL: @""];
  [encoder setFormBody: question];
  NSString *address = [NSString stringWithFormat: @"%@?%@",
    _endpoints.authorizationURL,
    [[[NSString alloc] initWithData: encoder.body
                           encoding: NSASCIIStringEncoding] autorelease]];
  NSURL *url = [NSURL URLWithString: address];
  VEUploadOnMain(^{
    opener(url);
  });

  NSString *code = [loopback waitForCodeWithState: state
                                          timeout: _signInTimeout
                                            error: &error];
  if (code == nil)
    return error;

  VEUploadRequest *request =
    [VEUploadRequest requestWithMethod: @"POST" URL: _endpoints.tokenURL];
  NSMutableDictionary *form = [NSMutableDictionary dictionary];
  [form setObject: @"authorization_code" forKey: @"grant_type"];
  [form setObject: code forKey: @"code"];
  [form setObject: verifier forKey: @"code_verifier"];
  [form setObject: [loopback redirectURI] forKey: @"redirect_uri"];
  [self addClient: client to: form];
  [request setFormBody: form];
  VEUploadResponse *response = [http send: request error: &error];
  if (response == nil)
    return error;
  NSDictionary *json = [response JSON];
  NSString *refresh = [json objectForKey: @"refresh_token"];
  if (response.status != 200)
    {
      error = VEUploadErrorForAnswer(response.status, response.body,
        [response.headers objectForKey: @"date"]);
      /* The code was refused: not a permission that was withdrawn. */
      if ([error code] == VEUploadErrorPermissionWithdrawn)
        error = VEUploadMakeError(VEUploadErrorSignInFailed,
          [[error userInfo] objectForKey: VEUploadErrorReasonKey]);
      return error;
    }
  if (![refresh isKindOfClass: [NSString class]] || [refresh length] == 0
      || ![[json objectForKey: @"access_token"] isKindOfClass: [NSString class]])
    return VEUploadMakeError(VEUploadErrorUnexpectedAnswer,
                             @"the token answer holds no tokens");

  /* What was really allowed: users can untick single permissions. */
  id granted = [json objectForKey: @"scope"];
  NSArray *have = [granted isKindOfClass: [NSString class]]
    ? [granted componentsSeparatedByString: @" "] : @[];
  if (![have containsObject: VEUploadScopeUpload]
      || ![have containsObject: VEUploadScopeRead])
    {
      [self revoke: refresh with: http];
      return VEUploadMakeError(VEUploadErrorPermissionMissing, nil);
    }

  /* The sign-in that was there before is replaced only when the new one
   * is complete. */
  [_lock lock];
  NSString *before = [[_refreshToken retain] autorelease];
  NSArray *scopesBefore = [[_scopes retain] autorelease];
  NSString *titleBefore = [[_channelTitle retain] autorelease];
  NSString *idBefore = [[_channelID retain] autorelease];
  [_refreshToken release];
  _refreshToken = [refresh copy];
  [_scopes release];
  _scopes = [have copy];
  [self takeAccessTokenFrom: json];
  [_lock unlock];

  BOOL complete = [self readChannelWith: http error: &error];
  [_lock lock];
  if (complete)
    complete = [self save: &error];
  if (!complete)
    {
      [_refreshToken release];
      _refreshToken = [before copy];
      [_scopes release];
      _scopes = [scopesBefore copy];
      [_channelTitle release];
      _channelTitle = [titleBefore copy];
      [_channelID release];
      _channelID = [idBefore copy];
      [_accessToken release];
      _accessToken = nil;
    }
  [_lock unlock];
  if (!complete)
    {
      [self revoke: refresh with: http];
      return error;
    }
  if (before != nil && ![before isEqualToString: refresh])
    [self revoke: before with: http];
  return nil;
}

- (void)signInThread:(NSDictionary *)work
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  [_lock lock];
  VEUploadLoopback *loopback = [[_loopback retain] autorelease];
  VEUploadHTTP *http = [[_signInHTTP retain] autorelease];
  [_lock unlock];

  NSError *error = [self signInWithScopes: [work objectForKey: @"scopes"]
                                   opener: [work objectForKey: @"opener"]
                                 loopback: loopback
                                     http: http];
  if ([http isCancelled] && error != nil)
    error = VEUploadMakeError(VEUploadErrorCancelled, nil);
  if (error == nil)
    [loopback answerWithTitle: UL(@"Signed in")
                         text: [NSString stringWithFormat:
      UL(@"VideoEdit can now upload videos to the YouTube channel %@, "
         @"when you ask it to. You can close this window and go back to "
         @"VideoEdit."), [self channelTitle]]];
  else
    [loopback answerWithTitle: UL(@"Not signed in")
                         text: [NSString stringWithFormat: @"%@ %@",
      [error localizedDescription],
      [error localizedRecoverySuggestion] ?: @""]];
  /* The port is closed before anybody hears that the sign-in is over. */
  [loopback close];

  [_lock lock];
  _signingIn = NO;
  [_lock unlock];
  void (^completion)(NSError *) = [work objectForKey: @"completion"];
  VEUploadOnMain(^{
    [[NSNotificationCenter defaultCenter]
      postNotificationName: VEUploadAccountDidChangeNotification
                    object: self];
    completion(error);
  });
  [pool release];
}

#pragma mark - Sign out

- (void)signOutWithCompletion:(void (^)(NSError *))completion
{
  [_lock lock];
  NSString *token = [[_refreshToken retain] autorelease];
  /* Gone from this computer at once, whatever Google answers. */
  [self forget];
  [_lock unlock];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VEUploadAccountDidChangeNotification
                  object: self];
  if (token == nil)
    {
      completion(nil);
      return;
    }
  [NSThread detachNewThreadSelector: @selector(signOutThread:)
                           toTarget: self
                         withObject: @{ @"token": token,
    @"completion": [[completion copy] autorelease] }];
}

- (void)signOutThread:(NSDictionary *)work
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  VEUploadHTTP *http =
    [[[VEUploadHTTP alloc] initWithEndpoints: _endpoints] autorelease];
  NSError *warning = nil;
  if (![self revoke: [work objectForKey: @"token"] with: http])
    warning = [NSError errorWithDomain: VEUploadErrorDomain
                                  code: VEUploadErrorNoNetwork
                              userInfo: @{ NSLocalizedDescriptionKey:
      UL(@"Signed out on this computer, but Google could not be told."),
      NSLocalizedRecoverySuggestionErrorKey:
      UL(@"VideoEdit has forgotten the sign-in and cannot upload any "
         @"more. To remove VideoEdit from the Google account as well, "
         @"open https://security.google.com/settings/security/permissions "
         @"in the browser.") }];
  void (^completion)(NSError *) = [work objectForKey: @"completion"];
  VEUploadOnMain(^{
    completion(warning);
  });
  [pool release];
}

@end
