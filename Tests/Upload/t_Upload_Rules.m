/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The rules of YouTube that can be checked before anything is sent: the
 * limits of title, description and tags, the declaration for children
 * that nobody may preset, chapters, where a token may be sent, how the
 * client ID is read and how files are kept private. */

#import "Testing.h"
#import "VEUploadTestServer.h"
#include <unistd.h>

static VEUploadMetadata *Good(void)
{
  VEUploadMetadata *metadata = [[[VEUploadMetadata alloc] init] autorelease];
  metadata.title = @"A walk";
  metadata.madeForKids = @NO;
  return metadata;
}

static NSString *Repeat(NSString *piece, NSUInteger count)
{
  return [@"" stringByPaddingToLength: count * [piece length]
                           withString: piece
                      startingAtIndex: 0];
}

static void Metadata(void)
{
  VEUploadMetadata *fresh = [[[VEUploadMetadata alloc] init] autorelease];
  PASS(fresh.visibility == VEUploadVisibilityPrivate,
       "a video is private unless the user says otherwise");
  PASS(fresh.madeForKids == nil,
       "whether it is made for children is not preset");
  fresh.title = @"A walk";
  PASS([[fresh problems] count] == 1
         && [[[fresh problems] objectAtIndex: 0]
              rangeOfString: @"children"].location != NSNotFound,
       "and it cannot be uploaded before that is decided");
  PASS_EXCEPTION([fresh videoResource], NSInternalInconsistencyException,
                 "metadata with a problem is never turned into a request");

  PASS([[Good() problems] count] == 0, "a title and the decision are enough");
  VEUploadMetadata *metadata = Good();
  metadata.title = @"  ";
  PASS([[metadata problems] count] == 1, "a title of spaces is none");
  metadata.title = Repeat(@"x", 100);
  PASS([[metadata problems] count] == 0, "100 characters are allowed");
  metadata.title = Repeat(@"x", 103);
  PASS([[metadata problems] count] == 1
         && [[[metadata problems] objectAtIndex: 0]
              rangeOfString: @"by 3"].location != NSNotFound,
       "101 are not, and the sentence says by how much to shorten");
  metadata.title = @"a <b> c";
  PASS([[metadata problems] count] == 1, "no < > in a title");

  metadata = Good();
  metadata.videoDescription = Repeat(@"\u00e4", 5000);
  PASS([[metadata problems] count] == 0,
       "5000 characters of description, counted as YouTube documents it");
  metadata.videoDescription = Repeat(@"a", 5001);
  PASS([[metadata problems] count] == 1, "5001 are too many");
  metadata.videoDescription = @"see <here>";
  PASS([[metadata problems] count] == 1, "no < > in a description");

  NSArray *split = @[ @"hiking", @"alps", @"the long way" ];
  PASS([[VEUploadMetadata tagsFromText: @" hiking, alps ,,the long way, "]
         isEqual: split],
       "tags are split at commas");
  NSArray *tags = @[ @"hiking", @"the long way" ];
  PASS([VEUploadMetadata countedLengthOfTags: tags] == 6 + 12 + 2 + 1,
       "a tag with a space counts its quotation marks, and the comma counts");
  metadata = Good();
  NSMutableArray *many = [NSMutableArray array];
  for (int i = 0; i < 46; i++)
    [many addObject: [NSString stringWithFormat: @"tag-number%d", 100 + i]];
  metadata.tags = many;
  PASS([VEUploadMetadata countedLengthOfTags: many] > 500
         && [[metadata problems] count] == 1,
       "more than 500 counted characters of tags are refused");
  metadata.tags = @[ @"a" ];
  PASS([[metadata problems] count] == 1,
       "a tag of one character would vanish silently, so it is refused");
  metadata.tags = @[ @"Alps", @"alps" ];
  PASS([[metadata problems] count] == 1, "and so is a tag that is there twice");
  metadata.tags = @[ Repeat(@"x", 101) ];
  PASS([[metadata problems] count] == 1, "and one of more than 100 characters");
  metadata.tags = @[];
  metadata.categoryID = @"999";
  PASS([[metadata problems] count] == 1, "the category must be one of YouTube's");

  metadata = Good();
  metadata.videoDescription = @"Text";
  metadata.tags = @[ @"hiking" ];
  metadata.visibility = VEUploadVisibilityUnlisted;
  metadata.madeForKids = @YES;
  NSDictionary *video = [metadata videoResource];
  PASS([[[video objectForKey: @"snippet"] objectForKey: @"title"]
         isEqual: @"A walk"]
       && [[[video objectForKey: @"snippet"] objectForKey: @"categoryId"]
            isEqual: @"22"]
       && [[[video objectForKey: @"snippet"] objectForKey: @"tags"]
            isEqual: metadata.tags],
       "the snippet holds what was typed, unchanged");
  PASS([[[video objectForKey: @"status"] objectForKey: @"privacyStatus"]
         isEqual: @"unlisted"]
       && [[[video objectForKey: @"status"]
             objectForKey: @"selfDeclaredMadeForKids"] isEqual: @YES],
       "the status names visibility and the declaration");
  PASS([[Good() videoResource] objectForKey: @"status"] != nil
         && [[[[Good() videoResource] objectForKey: @"status"]
               objectForKey: @"privacyStatus"] isEqual: @"private"],
       "private is sent as a word: left out, YouTube would publish");
  VEUploadMetadata *again =
    [VEUploadMetadata metadataWithPlist: [metadata plist]];
  PASS([[again videoResource] isEqual: video],
       "metadata survives being written down for a later start");
  PASS([VEUploadMetadata metadataWithPlist: [fresh plist]].madeForKids == nil,
       "and an open decision stays open");
}

static void Chapters(void)
{
  NSString *reason = nil;
  NSString *lines = [VEUploadChapters linesForNames: @[ @"Summit", @"Start", @"Way up" ]
                                              times: @[ @95.4, @0.0, @20.0 ]
                                           duration: 200.0
                                             reason: &reason];
  PASS([lines isEqual: @"0:00 Start\n0:20 Way up\n1:35 Summit"],
       "chapters are the named markers in order, as time and name");
  lines = [VEUploadChapters linesForNames: @[ @"Way up", @"Summit" ]
                                    times: @[ @20.0, @95.0 ]
                                 duration: 200.0
                                   reason: &reason];
  PASS([lines hasPrefix: @"0:00 "] && [[lines componentsSeparatedByString: @"\n"]
                                        count] == 3,
       "without a marker at the beginning a line 0:00 is put first");
  lines = [VEUploadChapters linesForNames: @[ @"Summit" ]
                                    times: @[ @95.0 ]
                                 duration: 200.0
                                   reason: &reason];
  PASS(lines == nil && [reason length] > 0,
       "fewer than three chapters are not offered, with a sentence why");
  reason = nil;
  lines = [VEUploadChapters linesForNames: @[ @"A", @"B", @"C" ]
                                    times: @[ @0.0, @20.0, @25.0 ]
                                 duration: 200.0
                                   reason: &reason];
  PASS(lines == nil && [reason rangeOfString: @"\"B\""].location != NSNotFound,
       "a chapter shorter than ten seconds is named");
  lines = [VEUploadChapters linesForNames: @[ @"A", @"B", @"C" ]
                                    times: @[ @0.0, @20.0, @195.0 ]
                                 duration: 200.0
                                   reason: &reason];
  PASS(lines == nil, "the last chapter counts up to the end of the film");
  lines = [VEUploadChapters linesForNames: @[ @"A", @"", @"B <1>", @"C" ]
                                    times: @[ @0.0, @50.0, @3700.0, @5000.0 ]
                                 duration: 7200.0
                                   reason: &reason];
  PASS([lines isEqual: @"0:00:00 A\n1:01:40 B 1\n1:23:20 C"],
       "markers without a name are no chapters; long films show hours");
}

static void Secrets(void)
{
  PASS([VEUploadTestHex([VEUploadSecrets sha256:
          [@"abc" dataUsingEncoding: NSASCIIStringEncoding]])
         isEqual: @"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"],
       "SHA-256 of abc");
  PASS([VEUploadTestHex([VEUploadSecrets sha256: [NSData data]])
         isEqual: @"e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"],
       "SHA-256 of nothing");
  NSData *long1 = [Repeat(@"a", 1000) dataUsingEncoding: NSASCIIStringEncoding];
  PASS([VEUploadTestHex([VEUploadSecrets sha256: long1])
         isEqual: @"41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3"],
       "SHA-256 over several blocks");
  /* RFC 7636, appendix B. */
  PASS([[VEUploadSecrets challengeForVerifier:
           @"dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"]
         isEqual: @"E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"],
       "the PKCE challenge is the one of the RFC's example");
  NSString *one = [VEUploadSecrets randomToken];
  NSString *two = [VEUploadSecrets randomToken];
  NSCharacterSet *other = [[NSCharacterSet characterSetWithCharactersInString:
    @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"]
      invertedSet];
  PASS([one length] == 43 && ![one isEqual: two]
         && [one rangeOfCharacterFromSet: other].location == NSNotFound,
       "a verifier has 43 characters of the allowed ones and is new each time");
}

static void Addresses(void)
{
  VEUploadEndpoints *google = [VEUploadEndpoints googleEndpoints];
  PASS([google.authorizationURL isEqual:
          @"https://accounts.google.com/o/oauth2/v2/auth"]
       && [google.tokenURL isEqual: @"https://oauth2.googleapis.com/token"]
       && [google.revocationURL isEqual: @"https://oauth2.googleapis.com/revoke"]
       && [google.uploadBase isEqual:
             @"https://www.googleapis.com/upload/youtube/v3"],
       "the addresses are Google's");
  PASS(![google isStandIn], "and they are not a stand-in");
  for (NSString *url in @[ google.authorizationURL, google.tokenURL,
         google.revocationURL, google.apiBase, google.uploadBase,
         @"https://www.googleapis.com/upload/youtube/v3/videos?upload_id=x" ])
    PASS([google allowsURL: url], "%s may be asked", [url UTF8String]);
  for (NSString *url in @[ @"http://www.googleapis.com/upload/x",
         @"https://www.googleapis.com.evil.example/upload",
         @"https://evil.example/www.googleapis.com",
         @"https://www.googleapis.com@evil.example/upload",
         @"https://evilgoogleapis.com/upload",
         @"http://127.0.0.1:8080/upload", @"file:///etc/passwd", @"" ])
    PASS(![google allowsURL: url], "%s never gets a token", [url UTF8String]);

  VEUploadHTTP *http =
    [[[VEUploadHTTP alloc] initWithEndpoints: google] autorelease];
  NSError *error = nil;
  PASS([http send: [VEUploadRequest requestWithMethod: @"GET"
                      URL: @"http://127.0.0.1:1/x"] error: &error] == nil
         && [error code] == VEUploadErrorUnexpectedAnswer,
       "a request to another address is refused before a byte is sent");
  NSString *source = [NSString stringWithContentsOfFile:
    @"../../Upload/VEUploadHTTP.m" encoding: NSUTF8StringEncoding error: NULL];
  PASS([source rangeOfString: @"CURLOPT_SSL_VERIFYPEER, 1L"].location != NSNotFound
       && [source rangeOfString: @"CURLOPT_SSL_VERIFYHOST, 2L"].location != NSNotFound
       && [source rangeOfString: @"VERIFYPEER, 0"].location == NSNotFound
       && [source rangeOfString: @"VERIFYHOST, 0"].location == NSNotFound,
       "certificates are checked and no line turns that off");
  NSFileManager *manager = [NSFileManager defaultManager];
  BOOL quiet = YES;
  for (NSString *directory in @[ @"../../Upload", @"../../Panels" ])
    for (NSString *file in [manager contentsOfDirectoryAtPath: directory
                                                        error: NULL])
      {
        if (![file hasPrefix: @"VEUpload"] || ![file hasSuffix: @".m"])
          continue;
        NSString *text = [NSString stringWithContentsOfFile:
          [directory stringByAppendingPathComponent: file]
          encoding: NSUTF8StringEncoding error: NULL];
        if ([text rangeOfString: @"getenv"].location != NSNotFound
            || [text rangeOfString: @"environment]"].location != NSNotFound
            || [text rangeOfString: @"NSLog"].location != NSNotFound)
          {
            quiet = NO;
            NSLog(@"%@ reads the environment or writes a log", file);
          }
      }
  PASS(quiet, "the upload reads nothing from the environment and logs nothing");
}

static void Client(void)
{
  PASS([VEUploadClient problemWithClientID:
          @"1234-abc.apps.googleusercontent.com"] == nil,
       "a client ID is recognized");
  PASS([VEUploadClient problemWithClientID: @""] != nil
       && [VEUploadClient problemWithClientID: @"hello"] != nil
       && [VEUploadClient problemWithClientID:
             @"x y.apps.googleusercontent.com"] != nil,
       "and what is none gets a sentence");

  VEUploadStore *store = VEUploadTestStore();
  PASS([VEUploadClient currentClientInStore: store] == nil,
       "VideoEdit has no client ID of its own");
  NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-client-%d.json", getpid()]];
  [@"{\"installed\":{\"client_id\":\"77-x.apps.googleusercontent.com\","
    @"\"client_secret\":\"not-so-secret\"}}"
    writeToFile: file atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  NSError *error = nil;
  VEUploadClient *client = [VEUploadClient clientFromJSONFile: file
                                                        error: &error];
  PASS([client.clientID isEqual: @"77-x.apps.googleusercontent.com"]
       && [client.clientSecret isEqual: @"not-so-secret"],
       "the file from the console gives the ID and what comes with it");
  [@"{\"web\":{\"client_id\":\"77-x.apps.googleusercontent.com\"}}"
    writeToFile: file atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  PASS([VEUploadClient clientFromJSONFile: file error: &error] == nil
       && [[error localizedRecoverySuggestion]
            rangeOfString: @"Desktop app"].location != NSNotFound,
       "a client of the wrong type is refused with the type that is needed");
  [@"nonsense" writeToFile: file atomically: YES
                  encoding: NSUTF8StringEncoding error: NULL];
  PASS([VEUploadClient clientFromJSONFile: file error: &error] == nil,
       "and so is a file that is something else");
  [[NSFileManager defaultManager] removeItemAtPath: file error: NULL];

  PASS([VEUploadClient saveClientID: @"77-x.apps.googleusercontent.com"
                             secret: @"not-so-secret"
                            inStore: store
                              error: &error],
       "a client can be kept");
  client = [VEUploadClient currentClientInStore: store];
  PASS([client.clientID isEqual: @"77-x.apps.googleusercontent.com"]
       && [client.clientSecret isEqual: @"not-so-secret"],
       "and is there afterwards");
  PASS(VEUploadTestMode(store.directory) == 0700
       && VEUploadTestMode([store pathOfFileNamed: @"client.plist"]) == 0600,
       "what comes with it is in a file only the user can read");
  id inDefaults = [[NSUserDefaults standardUserDefaults]
    persistentDomainForName: [[NSProcessInfo processInfo] processName]];
  PASS([[inDefaults description] rangeOfString: @"not-so-secret"].location
         == NSNotFound, "and not in the defaults");
  [VEUploadClient saveClientID: nil secret: nil inStore: store error: NULL];
  PASS([VEUploadClient currentClientInStore: store] == nil
       && VEUploadTestMode([store pathOfFileNamed: @"client.plist"]) == -1,
       "and can be forgotten again");
  [[NSUserDefaults standardUserDefaults] synchronize];
  [[NSFileManager defaultManager] removeItemAtPath: store.directory error: NULL];
}

static void Errors(void)
{
  NSData *(^body)(NSString *) = ^(NSString *reason) {
    return [[NSString stringWithFormat:
      @"{\"error\":{\"code\":403,\"message\":\"m\",\"errors\":[{\"reason\":\"%@\"}]}}",
      reason] dataUsingEncoding: NSUTF8StringEncoding];
  };
  NSDictionary *expected = @{
    @"quotaExceeded": @[ @403, @(VEUploadErrorQuotaUsedUp) ],
    @"rateLimitExceeded": @[ @403, @(VEUploadErrorQuotaUsedUp) ],
    @"uploadLimitExceeded": @[ @400, @(VEUploadErrorChannelLimit) ],
    @"youtubeSignupRequired": @[ @401, @(VEUploadErrorChannelMissing) ],
    @"authError": @[ @401, @(VEUploadErrorPermissionWithdrawn) ],
    @"insufficientPermissions": @[ @403, @(VEUploadErrorPermissionMissing) ],
    @"forbidden": @[ @403, @(VEUploadErrorNotAllowed) ],
    @"invalidTitle": @[ @400, @(VEUploadErrorMetadataRefused) ],
    @"uploadTooLarge": @[ @413, @(VEUploadErrorFileTooLarge) ],
    @"backendError": @[ @503, @(VEUploadErrorServiceBusy) ]
  };
  for (NSString *reason in expected)
    {
      NSArray *pair = [expected objectForKey: reason];
      NSError *error = VEUploadErrorForAnswer(
        [[pair objectAtIndex: 0] integerValue], body(reason), nil);
      PASS([error code] == [[pair objectAtIndex: 1] integerValue]
             && [[error localizedDescription] length] > 0
             && [[error localizedRecoverySuggestion] length] > 0,
           "%s has its own sentences", [reason UTF8String]);
    }
  NSError *grant = VEUploadErrorForAnswer(400,
    [@"{\"error\":\"invalid_grant\"}" dataUsingEncoding: NSUTF8StringEncoding],
    nil);
  PASS([grant code] == VEUploadErrorPermissionWithdrawn,
       "a refused refresh token means the permission is gone");
  grant = VEUploadErrorForAnswer(400,
    [@"{\"error\":\"invalid_grant\"}" dataUsingEncoding: NSUTF8StringEncoding],
    @"Tue, 01 Jan 2030 10:00:00 GMT");
  PASS([grant code] == VEUploadErrorClockWrong,
       "unless the clock of the answer is far from ours: then it is the clock");
  PASS(VEUploadErrorIsTemporary(VEUploadMakeError(VEUploadErrorNoNetwork, nil))
       && VEUploadErrorIsTemporary(VEUploadMakeError(VEUploadErrorServiceBusy, nil))
       && !VEUploadErrorIsTemporary(VEUploadMakeError(VEUploadErrorQuotaUsedUp, nil))
       && !VEUploadErrorIsTemporary(VEUploadMakeError(VEUploadErrorCertificate, nil)),
       "only a lost connection and a busy service are tried again");
  for (NSInteger code = VEUploadErrorCancelled;
       code <= VEUploadErrorCaptionsRefused; code++)
    if ([[VEUploadMakeError(code, nil) localizedDescription] length] == 0)
      PASS(NO, "error %ld has no sentence", (long)code);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("Rules of the upload")
  Metadata();
  Chapters();
  Secrets();
  Addresses();
  Client();
  Errors();
  END_SET("Rules of the upload")
  [pool release];
  return 0;
}
