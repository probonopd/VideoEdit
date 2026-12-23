/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Signing in to a YouTube channel, against the stand-in server: the
 * browser comes back to 127.0.0.1 on a port that is open only meanwhile,
 * state and PKCE are checked, the refresh token is kept in a private file,
 * an access token is renewed when it is old or refused, and Sign Out
 * revokes. */

#import "Testing.h"
#import "VEUploadTestServer.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

static NSString * const kClient = @"1234-test.apps.googleusercontent.com";

static BOOL PortIsOpen(int port)
{
  int fd = socket(AF_INET, SOCK_STREAM, 0);
  struct sockaddr_in address;
  memset(&address, 0, sizeof address);
  address.sin_family = AF_INET;
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  address.sin_port = htons((uint16_t)port);
  BOOL open = connect(fd, (struct sockaddr *)&address, sizeof address) == 0;
  close(fd);
  return open;
}

static int PortOfRedirect(NSDictionary *state)
{
  NSString *redirect = [[[[state objectForKey: @"auth_requests"] lastObject]
    objectForKey: @"query"] objectForKey: @"redirect_uri"];
  return [[[redirect componentsSeparatedByString: @":"] lastObject] intValue];
}

static VEUploadAccount *Account(VEUploadTestServer *server, VEUploadStore *store)
{
  return [[[VEUploadAccount alloc] initWithEndpoints: server.endpoints
                                               store: store] autorelease];
}

static BOOL FileHolds(NSString *path, NSString *text)
{
  NSString *content = [[[NSString alloc] initWithData:
    [NSData dataWithContentsOfFile: path] encoding: NSISOLatin1StringEncoding]
      autorelease];
  return [content rangeOfString: text].location != NSNotFound;
}

static VEUploadResponse *Channels(VEUploadAccount *account, NSError **error)
{
  VEUploadHTTP *http =
    [[[VEUploadHTTP alloc] initWithEndpoints: account.endpoints] autorelease];
  return [account sendAuthorized: [VEUploadRequest requestWithMethod: @"GET"
      URL: [account.endpoints.apiBase stringByAppendingString:
              @"/channels?part=snippet&mine=true"]]
                            with: http
                           error: error];
}

static void SignInAndOut(VEUploadTestServer *server)
{
  VEUploadStore *store = VEUploadTestStore();
  VEUploadAccount *account = Account(server, store);
  PASS(![account isSignedIn], "nobody is signed in at first");

  VEUploadTestSetClient(nil);
  __block BOOL opened = NO;
  __block NSError *result = nil;
  __block BOOL done = NO;
  [account signInWithScopes: nil opener: ^(NSURL *url) {
    (void)url;
    opened = YES;
  } completion: ^(NSError *error) {
    result = [error retain];
    done = YES;
  }];
  VEUploadTestWait(10.0, ^BOOL { return done; });
  PASS([result code] == VEUploadErrorNoClientID && !opened
         && [[result localizedRecoverySuggestion]
              rangeOfString: @"Preferences"].location != NSNotFound,
       "without a client ID no browser opens and a sentence says what to do");
  [result release];

  VEUploadTestSetClient(kClient);
  NSError *error = VEUploadTestSignIn(account, nil);
  PASS(error == nil && [account isSignedIn], "signing in works");
  PASS([[account channelTitle] isEqual: @"Stand-in Channel"]
         && [[account channelID] isEqual: @"UCstandin"],
       "and tells which channel it is");

  NSDictionary *state = [server state];
  NSDictionary *asked = [[[state objectForKey: @"auth_requests"] lastObject]
                          objectForKey: @"query"];
  PASS([[[[state objectForKey: @"auth_requests"] lastObject]
          objectForKey: @"problems"] count] == 0,
       "the question to Google has everything it needs");
  PASS([[asked objectForKey: @"code_challenge_method"] isEqual: @"S256"]
         && [[asked objectForKey: @"code_challenge"] length] == 43
         && [[asked objectForKey: @"state"] length] == 43,
       "with PKCE (S256) and a state that cannot be guessed");
  NSArray *scopes = [[asked objectForKey: @"scope"]
                      componentsSeparatedByString: @" "];
  PASS([scopes count] == 2 && [scopes containsObject: VEUploadScopeUpload]
         && [scopes containsObject: VEUploadScopeRead],
       "it asks for uploading and reading the channel, nothing more");
  NSString *redirect = [asked objectForKey: @"redirect_uri"];
  int port = PortOfRedirect(state);
  NSString *expected = [NSString stringWithFormat: @"http://127.0.0.1:%d",
                                 port];
  PASS([redirect isEqual: expected] && port > 1024,
       "the browser is sent back to 127.0.0.1 on a port of its own");
  PASS(!PortIsOpen(port), "which is closed again when the sign-in is over");
  NSDictionary *exchange = [[state objectForKey: @"token_requests"] lastObject];
  PASS([[exchange objectForKey: @"code_verifier"] length] == 43
         && [[exchange objectForKey: @"client_id"] isEqual: kClient]
         && [exchange objectForKey: @"client_secret"] == nil,
       "the code is exchanged with the verifier and without a secret");
  PASS([[state objectForKey: @"last_page"]
         rangeOfString: @"Stand-in Channel"].location != NSNotFound,
       "the page in the browser says which channel is signed in");

  NSString *file = [store pathOfFileNamed: @"account.plist"];
  NSString *refresh = [[[state objectForKey: @"refresh_tokens"] allKeys]
                        lastObject];
  PASS(VEUploadTestMode(file) == 0600 && VEUploadTestMode(store.directory) == 0700,
       "the sign-in is kept in a file that only the user can read");
  PASS(FileHolds(file, refresh), "it holds the refresh token");
  PASS(!FileHolds(file, @"access-"), "and never an access token");

  /* The application was quit and started again. */
  VEUploadAccount *later = Account(server, store);
  PASS([later isSignedIn] && [[later channelTitle] isEqual: @"Stand-in Channel"]
         && [later hasScope: VEUploadScopeUpload]
         && ![later hasScope: VEUploadScopeCaptions],
       "after a new start the channel is still signed in");
  VEUploadResponse *response = Channels(later, &error);
  NSUInteger renewals = 0;
  for (NSDictionary *request in [[server state] objectForKey: @"token_requests"])
    if ([[request objectForKey: @"grant_type"] isEqual: @"refresh_token"])
      renewals++;
  PASS(response.status == 200 && renewals == 1,
       "and gets an access token from the refresh token");
  Channels(later, &error);
  renewals = 0;
  for (NSDictionary *request in [[server state] objectForKey: @"token_requests"])
    if ([[request objectForKey: @"grant_type"] isEqual: @"refresh_token"])
      renewals++;
  PASS(renewals == 1, "which it uses again while it is good");

  [server control: @{ @"expire_access_tokens": @YES }];
  response = Channels(later, &error);
  renewals = 0;
  for (NSDictionary *request in [[server state] objectForKey: @"token_requests"])
    if ([[request objectForKey: @"grant_type"] isEqual: @"refresh_token"])
      renewals++;
  PASS(response.status == 200 && renewals == 2,
       "an access token that is refused is renewed once and the request repeated");

  [server control: @{ @"expires_in": @30 }];
  [server control: @{ @"expire_access_tokens": @YES }];
  Channels(later, &error);
  Channels(later, &error);
  renewals = 0;
  for (NSDictionary *request in [[server state] objectForKey: @"token_requests"])
    if ([[request objectForKey: @"grant_type"] isEqual: @"refresh_token"])
      renewals++;
  PASS(renewals == 4, "a token with less than a minute left is renewed before use");
  [server control: @{ @"expires_in": @3600 }];

  /* Captions need more; the user is asked again, for that as well. */
  error = VEUploadTestSignIn(later, @[ VEUploadScopeCaptions ]);
  state = [server state];
  PASS(error == nil && [later hasScope: VEUploadScopeCaptions]
         && [[[[[state objectForKey: @"auth_requests"] lastObject]
               objectForKey: @"query"] objectForKey: @"scope"]
              rangeOfString: @"youtube.force-ssl"].location != NSNotFound,
       "the permission for captions is asked for only when it is wanted");
  PASS([[state objectForKey: @"revoked"] containsObject: refresh]
         && [[state objectForKey: @"refresh_tokens"] count] == 1,
       "and the token it replaces is revoked");

  refresh = [[[state objectForKey: @"refresh_tokens"] allKeys] lastObject];
  done = NO;
  __block NSError *warning = nil;
  [later signOutWithCompletion: ^(NSError *problem) {
    warning = [problem retain];
    done = YES;
  }];
  PASS(![later isSignedIn] && VEUploadTestMode(file) == -1,
       "Sign Out forgets the channel and removes the file at once");
  VEUploadTestWait(10.0, ^BOOL { return done; });
  state = [server state];
  PASS(warning == nil && [[state objectForKey: @"revoked"] containsObject: refresh]
         && [[state objectForKey: @"refresh_tokens"] count] == 0,
       "and has Google revoke the token");
  PASS(Channels(later, &error) == nil && [error code] == VEUploadErrorNotSignedIn,
       "after which nothing can be sent in the channel's name");

  /* Sign Out without a network. */
  error = VEUploadTestSignIn(later, nil);
  [server control: @{ @"faults": @{ @"revoke": @[ @{ @"code": @503 } ] } }];
  done = NO;
  [later signOutWithCompletion: ^(NSError *problem) {
    warning = [problem retain];
    done = YES;
  }];
  VEUploadTestWait(10.0, ^BOOL { return done; });
  PASS(error == nil && ![later isSignedIn] && warning != nil
         && [[warning localizedRecoverySuggestion] rangeOfString:
              @"https://security.google.com/settings/security/permissions"]
              .location != NSNotFound,
       "when Google cannot be told, it is signed out here and says where to "
       "revoke by hand");
  [warning release];
  [server control: @{ @"revoke_all": @YES }];
  [[NSFileManager defaultManager] removeItemAtPath: store.directory error: NULL];
}

static void Refusals(VEUploadTestServer *server)
{
  VEUploadStore *store = VEUploadTestStore();
  VEUploadAccount *account = Account(server, store);
  VEUploadTestSetClient(kClient);

  /* An answer that carries another state: forged, or of another sign-in. */
  NSUInteger exchanges = [[[server state] objectForKey: @"token_requests"] count];
  [server control: @{ @"consent": @"wrong_state" }];
  account.signInTimeout = 2.0;
  NSError *error = VEUploadTestSignIn(account, nil);
  NSDictionary *state = [server state];
  PASS([error code] == VEUploadErrorSignInTimedOut && ![account isSignedIn],
       "an answer with the wrong state signs nobody in");
  PASS([[state objectForKey: @"token_requests"] count] == exchanges,
       "its code is never sent to Google");
  PASS([[state objectForKey: @"last_page"]
         rangeOfString: @"does not belong"].location != NSNotFound,
       "and the browser shows a page that says so");
  PASS(!PortIsOpen(PortOfRedirect(state)), "the port is closed after the time");
  account.signInTimeout = 300.0;

  [server control: @{ @"consent": @"deny" }];
  error = VEUploadTestSignIn(account, nil);
  PASS([error code] == VEUploadErrorSignInRefused && ![account isSignedIn],
       "Cancel on Google's page ends the sign-in with a sentence");

  [server control: @{ @"consent": @"ignore" }];
  __block BOOL done = NO;
  __block NSInteger code = 0;
  NSDate *begin = [NSDate date];
  [account signInWithScopes: nil opener: ^(NSURL *url) {
    VEUploadHTTP *http = [[[VEUploadHTTP alloc]
      initWithEndpoints: server.endpoints] autorelease];
    [http send: [VEUploadRequest requestWithMethod: @"GET"
                                               URL: [url absoluteString]]
         error: NULL];
  } completion: ^(NSError *problem) {
    code = [problem code];
    done = YES;
  }];
  PASS([account isSigningIn], "while the browser is open the sign-in runs");
  VEUploadTestWait(1.0, ^BOOL { return NO; });
  int port = PortOfRedirect([server state]);
  PASS(PortIsOpen(port), "and the port listens");
  [account cancelSignIn];
  VEUploadTestWait(10.0, ^BOOL { return done; });
  PASS(code == VEUploadErrorCancelled && -[begin timeIntervalSinceNow] < 5.0
         && ![account isSigningIn] && !PortIsOpen(port),
       "it can be cancelled, which closes the port at once");

  /* The user unticked uploading on Google's page. */
  [server control: @{ @"consent": @"grant",
                      @"grant_scopes": @[ VEUploadScopeRead ] }];
  error = VEUploadTestSignIn(account, nil);
  state = [server state];
  PASS([error code] == VEUploadErrorPermissionMissing && ![account isSignedIn]
         && [[state objectForKey: @"refresh_tokens"] count] == 0,
       "a sign-in without the permission to upload is not kept, and revoked");
  [server control: @{ @"grant_scopes": [NSNull null] }];

  [server control: @{ @"channel": [NSNull null] }];
  error = VEUploadTestSignIn(account, nil);
  state = [server state];
  PASS([error code] == VEUploadErrorChannelMissing && ![account isSignedIn]
         && [[state objectForKey: @"refresh_tokens"] count] == 0
         && VEUploadTestMode([store pathOfFileNamed: @"account.plist"]) == -1,
       "an account without a channel is not signed in, with a sentence why");
  [server control: @{ @"channel": @{ @"id": @"UCstandin",
                                      @"title": @"Stand-in Channel" } }];

  /* A secret that came with the client file is sent along. */
  [VEUploadClient saveClientID: kClient secret: @"not-so-secret"
                       inStore: store error: NULL];
  error = VEUploadTestSignIn(account, nil);
  state = [server state];
  PASS(error == nil && [[[[state objectForKey: @"token_requests"] lastObject]
          objectForKey: @"client_secret"] isEqual: @"not-so-secret"],
       "the secret of a client file is sent when there is one");
  [VEUploadClient saveClientID: nil secret: nil inStore: store error: NULL];
  [[NSUserDefaults standardUserDefaults] synchronize];
  VEUploadTestSetClient(kClient);

  /* The user removed VideoEdit in the Google account. */
  PASS([account isSignedIn], "signed in");
  [server control: @{ @"revoke_all": @YES }];
  PASS(Channels(account, &error) == nil
         && [error code] == VEUploadErrorPermissionWithdrawn,
       "a permission that was withdrawn at Google is told in plain words");
  PASS(![account isSignedIn]
         && VEUploadTestMode([store pathOfFileNamed: @"account.plist"]) == -1,
       "and the channel is signed out here as well");

  /* Google is down while the code is exchanged. */
  [server control: @{ @"faults": @{ @"token": @[ @{ @"code": @503 } ] } }];
  error = VEUploadTestSignIn(account, nil);
  PASS([error code] == VEUploadErrorServiceBusy && ![account isSignedIn],
       "a sign-in that Google cannot finish leaves nobody signed in");
  [[NSFileManager defaultManager] removeItemAtPath: store.directory error: NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("Signing in")
  VEUploadTestServer *server = [VEUploadTestServer startedServer];
  SignInAndOut(server);
  Refusals(server);
  [server stop];
  END_SET("Signing in")
  [pool release];
  return 0;
}
