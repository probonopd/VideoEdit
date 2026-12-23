/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Sending a film in pieces, against the stand-in server: what arrives is
 * the file, byte for byte, also after a cut connection, a busy service, an
 * access token that ran out, and after the application was quit in the
 * middle; errors that waiting cannot cure end the upload with their
 * sentence and leave it to be continued. */

#import "Testing.h"
#import "VEUploadTestServer.h"

static NSString * const kClient = @"1234-test.apps.googleusercontent.com";
static const unsigned long long kUnit = 256 * 1024;
/* Five pieces and a rest. */
static const NSUInteger kFilmBytes = 5 * 256 * 1024 + 70001;

static VEUploadTestServer *server;
static VEUploadStore *store;
static VEUploadAccount *account;
static NSString *folder;

static VEUploadMetadata *Metadata(void)
{
  VEUploadMetadata *metadata = [[[VEUploadMetadata alloc] init] autorelease];
  metadata.title = @"A walk \u00fcber the hill";
  metadata.videoDescription = @"0:00 Start";
  metadata.tags = @[ @"hiking", @"the long way" ];
  metadata.madeForKids = @NO;
  return metadata;
}

typedef struct
{
  VEUploadResult *result;
  NSError *error;
  NSUInteger changes;
  BOOL backwards;
  BOOL waited;
} Outcome;

/* Runs an upload to its end. `during` is called with every change. */
static Outcome Run(VEUploadJob *job, unsigned long long piece,
                   void (^during)(VEUploader *uploader))
{
  VEUploader *uploader = [[[VEUploader alloc] initWithJob: job
                                                  account: account
                                                    store: store] autorelease];
  uploader.pieceSize = piece;
  uploader.pauseScale = 0.02;
  __block Outcome outcome = { nil, nil, 0, NO, NO };
  __block BOOL done = NO;
  __block unsigned long long last = 0;
  uploader.changeHandler = ^{
    outcome.changes++;
    if (uploader.phase == VEUploaderPhaseSending)
      {
        if (uploader.bytesSent > uploader.bytesTotal)
          outcome.backwards = YES;
        last = uploader.bytesSent;
      }
    if (uploader.phase == VEUploaderPhaseWaiting
        && uploader.waitingFor != nil)
      outcome.waited = YES;
    if (during != nil)
      during(uploader);
  };
  uploader.completionHandler = ^(VEUploadResult *result, NSError *error) {
    outcome.result = [result retain];
    outcome.error = [error retain];
    done = YES;
  };
  [uploader start];
  if (!VEUploadTestWait(60.0, ^BOOL { return done; }))
    [NSException raise: NSInternalInconsistencyException
                format: @"the upload never ended"];
  [outcome.result autorelease];
  [outcome.error autorelease];
  (void)last;
  return outcome;
}

static NSDictionary *SessionOf(NSDictionary *state, NSString *videoID)
{
  NSDictionary *sessions = [state objectForKey: @"sessions"];
  for (NSString *name in sessions)
    if ([[[sessions objectForKey: name] objectForKey: @"id"] isEqual: videoID])
      return [sessions objectForKey: name];
  return nil;
}

static BOOL Arrived(NSString *path, VEUploadResult *result)
{
  NSString *sum = VEUploadTestHex([VEUploadSecrets sha256:
                    [NSData dataWithContentsOfFile: path]]);
  NSDictionary *session = SessionOf([server state], result.videoID);
  return session != nil && [[session objectForKey: @"sha256"] isEqual: sum];
}

static NSUInteger Count(NSString *key)
{
  id value = [[server state] objectForKey: key];
  return [value isKindOfClass: [NSArray class]] ? [value count]
                                                : [value unsignedIntegerValue];
}

static void Faults(NSDictionary *faults)
{
  [server control: @{ @"faults": faults }];
}

static VEUploadJob *NewJob(NSString **film)
{
  *film = VEUploadTestFilm(folder, kFilmBytes);
  return [VEUploadJob jobWithFile: *film metadata: Metadata()];
}

static void Plain(void)
{
  NSString *film = nil;
  VEUploadJob *job = NewJob(&film);
  NSUInteger putsBefore = Count(@"puts");
  Outcome outcome = Run(job, kUnit, nil);
  PASS(outcome.error == nil && [outcome.result.videoID length] > 0,
       "a film is uploaded");
  PASS(Arrived(film, outcome.result),
       "what arrives is the file, byte for byte");
  NSDictionary *state = [server state];
  NSArray *puts = [state objectForKey: @"puts"];
  BOOL pieces = [puts count] - putsBefore == 6;
  for (NSUInteger i = putsBefore; i < [puts count]; i++)
    {
      NSArray *put = [puts objectAtIndex: i];
      unsigned long long first = [[put objectAtIndex: 1] unsignedLongLongValue];
      unsigned long long last = [[put objectAtIndex: 2] unsignedLongLongValue];
      if (first != (i - putsBefore) * kUnit
          || (i + 1 < [puts count] && last - first + 1 != kUnit))
        pieces = NO;
    }
  PASS(pieces, "in six pieces of 256 KiB, one after the other");
  NSDictionary *session = SessionOf(state, outcome.result.videoID);
  NSDictionary *video = [session objectForKey: @"video"];
  PASS([[[video objectForKey: @"snippet"] objectForKey: @"title"]
         isEqual: @"A walk \u00fcber the hill"]
       && [[[video objectForKey: @"snippet"] objectForKey: @"tags"]
            isEqual: Metadata().tags]
       && [[[video objectForKey: @"snippet"] objectForKey: @"description"]
            isEqual: @"0:00 Start"],
       "title, description and tags arrive as they were typed");
  PASS([[[video objectForKey: @"status"] objectForKey: @"privacyStatus"]
         isEqual: @"private"]
       && [[[video objectForKey: @"status"]
             objectForKey: @"selfDeclaredMadeForKids"] isEqual: @NO],
       "private, and with the declaration for children");
  PASS([[session objectForKey: @"content_type"] isEqual: @"video/mp4"],
       "the kind of file is named");
  PASS([outcome.result.link hasSuffix: outcome.result.videoID]
         && [outcome.result.privacyStatus isEqual: @"private"]
         && [outcome.result.warnings count] == 0,
       "the result has the link and the visibility YouTube has set");
  PASS(outcome.changes >= 6 && !outcome.backwards,
       "progress is reported and never beyond the size of the film");
  PASS([VEUploadJob pendingJobInStore: store] == nil,
       "nothing is left to continue");

  /* A film smaller than one piece, in pieces of the usual size. */
  NSString *small = VEUploadTestFilm(folder, 4321);
  outcome = Run([VEUploadJob jobWithFile: small metadata: Metadata()],
                8 * 1024 * 1024, nil);
  PASS(outcome.error == nil && Arrived(small, outcome.result),
       "a small film goes in one piece");
}

static void Interruptions(void)
{
  NSString *film = nil;

  /* The connection breaks in the middle of the first piece of 512 KiB;
   * YouTube has kept 256 KiB of it. */
  VEUploadJob *job = NewJob(&film);
  NSUInteger queries = Count(@"status_queries");
  NSUInteger inits = Count(@"inits");
  Faults(@{ @"cut": @[ @{ @"after": @300000 } ] });
  Outcome outcome = Run(job, 2 * kUnit, nil);
  PASS(outcome.error == nil && Arrived(film, outcome.result),
       "after a cut connection the upload goes on and the file arrives whole");
  PASS(Count(@"status_queries") == queries + 1 && Count(@"inits") == inits + 1,
       "it asks how far it got instead of starting again");
  NSArray *puts = [[server state] objectForKey: @"puts"];
  NSArray *second = [puts objectAtIndex: [puts count] - 3];
  PASS([[second objectAtIndex: 1] unsignedLongLongValue] == kUnit,
       "and goes on behind the last byte that arrived");
  PASS(outcome.waited, "while it waits, it says what it is waiting for");

  /* The whole piece arrived, but the answer was lost. */
  job = NewJob(&film);
  Faults(@{ @"cut": @[ @{ @"after": @(kUnit) } ] });
  outcome = Run(job, kUnit, nil);
  PASS(outcome.error == nil && Arrived(film, outcome.result),
       "a piece whose answer was lost is not sent twice");

  /* The very last answer is lost: the film is up, only we do not know. */
  NSString *small = VEUploadTestFilm(folder, 5000);
  Faults(@{ @"cut": @[ @{ @"after": @5000 } ] });
  outcome = Run([VEUploadJob jobWithFile: small metadata: Metadata()],
                kUnit, nil);
  PASS(outcome.error == nil && Arrived(small, outcome.result),
       "when the last answer is lost, asking again finds the finished video");

  /* YouTube is busy: 503 twice for a piece, once with a wish to wait. */
  job = NewJob(&film);
  Faults(@{ @"put": @[ @{ @"code": @503 },
                       @{ @"code": @502, @"retry_after": @1 } ],
            @"init": @[ @{ @"code": @500 } ],
            @"query": @[ @{ @"code": @504 } ] });
  outcome = Run(job, kUnit, nil);
  PASS(outcome.error == nil && Arrived(film, outcome.result),
       "500, 502, 503 and 504 are waited out, at every step");

  /* The connection is dropped before anything is read. */
  job = NewJob(&film);
  Faults(@{ @"put": @[ @{ @"kind": @"drop" }, @{ @"kind": @"drop" } ] });
  outcome = Run(job, kUnit, nil);
  PASS(outcome.error == nil && Arrived(film, outcome.result),
       "a connection that is refused twice is tried a third time");

  /* The access token runs out in the middle. */
  job = NewJob(&film);
  [server control: @{ @"put_delay": @0.05 }];
  __block BOOL expired = NO;
  outcome = Run(job, kUnit, ^(VEUploader *uploader) {
    if (!expired && uploader.bytesSent >= 2 * kUnit)
      {
        expired = YES;
        [server control: @{ @"expire_access_tokens": @YES }];
      }
  });
  [server control: @{ @"put_delay": @0 }];
  PASS(expired && outcome.error == nil && Arrived(film, outcome.result),
       "an access token that runs out during the upload is renewed");

  /* YouTube has forgotten the session in the middle. */
  job = NewJob(&film);
  inits = Count(@"inits");
  Faults(@{ @"put": @[ @{ @"code": @308 }, @{ @"code": @404 } ] });
  outcome = Run(job, kUnit, nil);
  PASS(outcome.error == nil && Arrived(film, outcome.result)
         && Count(@"inits") == inits + 2,
       "a session that YouTube forgot is begun again, once");
}

static void GoingOnLater(void)
{
  NSString *film = nil;
  VEUploadJob *job = NewJob(&film);
  NSUInteger inits = Count(@"inits");
  [server control: @{ @"put_delay": @0.05 }];
  __block int pieces = 0;
  __block VEUploader *running = nil;
  /* Quit in the middle: the process is gone, the job file is not. Here
   * the next piece fails for good, which leaves the same state behind. */
  Outcome outcome = Run(job, kUnit, ^(VEUploader *uploader) {
    running = uploader;
    if (pieces == 0 && uploader.bytesSent >= 2 * kUnit)
      {
        pieces = 1;
        [server control: @{ @"faults": @{ @"put": @[
          @{ @"code": @403, @"reason": @"forbidden" } ] } }];
      }
  });
  [server control: @{ @"put_delay": @0 }];
  PASS([outcome.error code] == VEUploadErrorNotAllowed,
       "an answer that waiting cannot cure ends the upload with its sentence");
  VEUploadJob *kept = [VEUploadJob pendingJobInStore: store];
  PASS(kept != nil && [kept.sessionURL length] > 0 && kept.videoID == nil
         && [kept.path isEqual: film]
         && [kept.metadata.title isEqual: @"A walk \u00fcber the hill"],
       "the unfinished upload is written down");
  NSString *file = [store pathOfFileNamed: @"upload.plist"];
  NSString *text = [NSString stringWithContentsOfFile: file
                                             encoding: NSUTF8StringEncoding
                                                error: NULL];
  PASS(VEUploadTestMode(file) == 0600
         && [text rangeOfString: @"access-"].location == NSNotFound
         && [text rangeOfString: @"refresh-"].location == NSNotFound,
       "in a private file that holds no token");

  NSUInteger putsBefore = Count(@"puts");
  outcome = Run(kept, kUnit, nil);
  NSArray *puts = [[server state] objectForKey: @"puts"];
  PASS(outcome.error == nil && Arrived(film, outcome.result),
       "after a new start it is finished and the file arrives whole");
  PASS(Count(@"inits") == inits + 1
         && [[[puts objectAtIndex: putsBefore] objectAtIndex: 1]
              unsignedLongLongValue] >= 2 * kUnit,
       "in the same session, from where it stopped");
  PASS([VEUploadJob pendingJobInStore: store] == nil, "and is then forgotten");

  /* The session is gone when it is taken up again. */
  job = NewJob(&film);
  Faults(@{ @"put": @[ @{ @"code": @403, @"reason": @"forbidden" } ] });
  outcome = Run(job, kUnit, nil);
  kept = [VEUploadJob pendingJobInStore: store];
  inits = Count(@"inits");
  Faults(@{ @"query": @[ @{ @"code": @404 } ] });
  outcome = Run(kept, kUnit, nil);
  PASS(outcome.error == nil && Arrived(film, outcome.result)
         && Count(@"inits") == inits + 1,
       "an upload whose session has expired meanwhile begins anew by itself");

  /* The file was exported again in between. */
  job = NewJob(&film);
  Faults(@{ @"put": @[ @{ @"code": @403, @"reason": @"forbidden" } ] });
  outcome = Run(job, kUnit, nil);
  kept = [VEUploadJob pendingJobInStore: store];
  [[@"another film" dataUsingEncoding: NSASCIIStringEncoding]
    writeToFile: film atomically: NO];
  NSUInteger puts2 = Count(@"puts");
  outcome = Run(kept, kUnit, nil);
  PASS([outcome.error code] == VEUploadErrorFileChanged && Count(@"puts") == puts2,
       "a file that changed is not continued");
  [[NSFileManager defaultManager] removeItemAtPath: film error: NULL];
  outcome = Run(kept, kUnit, nil);
  PASS([outcome.error code] == VEUploadErrorFileMissing,
       "and a file that is gone is named as that");
  [kept discardFromStore: store];
  PASS([VEUploadJob pendingJobInStore: store] == nil, "it can be discarded");
  (void)running;
}

static void Refusals(void)
{
  NSString *film = nil;
  NSDictionary *cases = @{
    @"quotaExceeded": @[ @403, @(VEUploadErrorQuotaUsedUp) ],
    @"youtubeSignupRequired": @[ @401, @(VEUploadErrorChannelMissing) ],
    @"uploadLimitExceeded": @[ @400, @(VEUploadErrorChannelLimit) ],
    @"invalidTitle": @[ @400, @(VEUploadErrorMetadataRefused) ],
    @"forbidden": @[ @403, @(VEUploadErrorNotAllowed) ]
  };
  for (NSString *reason in cases)
    {
      NSArray *pair = [cases objectForKey: reason];
      VEUploadJob *job = NewJob(&film);
      NSUInteger puts = Count(@"puts");
      Faults(@{ @"init": @[ @{ @"code": [pair objectAtIndex: 0],
                               @"reason": reason } ] });
      Outcome outcome = Run(job, kUnit, nil);
      PASS([outcome.error code] == [[pair objectAtIndex: 1] integerValue]
             && Count(@"puts") == puts
             && [[outcome.error localizedRecoverySuggestion] length] > 20,
           "%s ends the upload before a byte of the film is sent, with a "
           "sentence", [reason UTF8String]);
      if ([reason isEqual: @"invalidTitle"])
        PASS([[outcome.error localizedRecoverySuggestion]
               rangeOfString: @"title"].location != NSNotFound,
             "which names the field to change");
      [[VEUploadJob pendingJobInStore: store] discardFromStore: store];
    }

  /* A film that is too large never leaves the computer; a sparse file
   * stands for it. */
  NSString *huge = [folder stringByAppendingPathComponent: @"huge.mp4"];
  [[NSFileManager defaultManager] createFileAtPath: huge contents: nil
                                        attributes: nil];
  NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath: huge];
  [handle truncateFileAtOffset: (256ULL << 30) + 1];
  [handle closeFile];
  NSUInteger inits = Count(@"inits");
  Outcome outcome = Run([VEUploadJob jobWithFile: huge metadata: Metadata()],
                        kUnit, nil);
  PASS([outcome.error code] == VEUploadErrorFileTooLarge
         && Count(@"inits") == inits,
       "more than 256 GiB are refused here, before YouTube is asked");
  [[NSFileManager defaultManager] removeItemAtPath: huge error: NULL];

  /* Cancel while it waits for the connection. */
  VEUploadJob *job = NewJob(&film);
  NSMutableArray *drops = [NSMutableArray array];
  for (int i = 0; i < 50; i++)
    [drops addObject: @{ @"kind": @"drop" }];
  Faults(@{ @"put": drops });
  NSDate *begin = [NSDate date];
  __block BOOL cancelled = NO;
  outcome = Run(job, kUnit, ^(VEUploader *uploader) {
    if (!cancelled && uploader.phase == VEUploaderPhaseWaiting)
      {
        cancelled = YES;
        [uploader cancel];
      }
  });
  PASS(cancelled && [outcome.error code] == VEUploadErrorCancelled
         && -[begin timeIntervalSinceNow] < 10.0,
       "Cancel ends an upload that waits for the connection at once");
  PASS([VEUploadJob pendingJobInStore: store] == nil,
       "and a cancelled upload is forgotten");
  Faults(@{});

  /* Cancel in the middle of sending. */
  [server control: @{ @"put_delay": @0.2 }];
  job = NewJob(&film);
  cancelled = NO;
  outcome = Run(job, kUnit, ^(VEUploader *uploader) {
    if (!cancelled && uploader.bytesSent >= kUnit)
      {
        cancelled = YES;
        [uploader cancel];
      }
  });
  PASS(cancelled && [outcome.error code] == VEUploadErrorCancelled
         && outcome.result == nil,
       "Cancel while sending ends it without a video");

  /* The permission is withdrawn while the film is on its way. */
  job = NewJob(&film);
  __block BOOL revoked = NO;
  outcome = Run(job, kUnit, ^(VEUploader *uploader) {
    if (!revoked && uploader.bytesSent >= kUnit)
      {
        revoked = YES;
        [server control: @{ @"revoke_all": @YES }];
      }
  });
  PASS(revoked && [outcome.error code] == VEUploadErrorPermissionWithdrawn
         && ![account isSignedIn],
       "a permission withdrawn during the upload ends it with that sentence");
  [server control: @{ @"put_delay": @0 }];
  PASS([VEUploadJob pendingJobInStore: store] != nil,
       "and the upload can go on after signing in again");
  NSError *error = VEUploadTestSignIn(account, @[ VEUploadScopeCaptions ]);
  outcome = Run([VEUploadJob pendingJobInStore: store], kUnit, nil);
  PASS(error == nil && outcome.error == nil && Arrived(film, outcome.result),
       "which it does");
}

static void Extras(void)
{
  NSString *film = nil;
  VEUploadJob *job = NewJob(&film);
  NSString *picture = [store pathOfFileNamed: @"thumbnail.jpg"];
  unsigned char jpeg[] = { 0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4, 0xff, 0xd9 };
  [[NSData dataWithBytes: jpeg length: sizeof jpeg] writeToFile: picture
                                                     atomically: NO];
  NSString *subtitles = [store pathOfFileNamed: @"captions.srt"];
  NSString *srt = @"1\n00:00:01,000 --> 00:00:03,000\nGr\u00fc\u00df Gott\n";
  [srt writeToFile: subtitles atomically: NO encoding: NSUTF8StringEncoding
             error: NULL];
  job.thumbnailPath = picture;
  job.captionsPath = subtitles;
  job.captionsLanguage = @"de";
  job.removesFileWhenDone = YES;
  __block BOOL sawThumbnail = NO;
  __block BOOL sawCaptions = NO;
  Outcome outcome = Run(job, kUnit, ^(VEUploader *uploader) {
    if (uploader.phase == VEUploaderPhaseThumbnail)
      sawThumbnail = YES;
    if (uploader.phase == VEUploaderPhaseCaptions)
      sawCaptions = YES;
  });
  NSDictionary *state = [server state];
  NSDictionary *thumbnail = [[state objectForKey: @"thumbnails"] lastObject];
  NSDictionary *captions = [[state objectForKey: @"captions"] lastObject];
  PASS(outcome.error == nil && [outcome.result.warnings count] == 0
         && sawThumbnail && sawCaptions,
       "thumbnail and captions follow the film");
  PASS([[thumbnail objectForKey: @"video"] isEqual: outcome.result.videoID]
         && [[thumbnail objectForKey: @"jpeg"] boolValue]
         && [[thumbnail objectForKey: @"size"] intValue] == (int)sizeof jpeg
         && [[thumbnail objectForKey: @"type"] isEqual: @"image/jpeg"],
       "the picture arrives for that video");
  PASS([[[captions objectForKey: @"snippet"] objectForKey: @"videoId"]
         isEqual: outcome.result.videoID]
       && [[[captions objectForKey: @"snippet"] objectForKey: @"language"]
            isEqual: @"de"]
       && [[captions objectForKey: @"text"] isEqual: srt],
       "the subtitles arrive with their times, umlauts and language");
  NSFileManager *manager = [NSFileManager defaultManager];
  PASS(![manager fileExistsAtPath: film] && ![manager fileExistsAtPath: picture]
         && ![manager fileExistsAtPath: subtitles],
       "what was made only for the upload is removed afterwards");

  /* YouTube refuses the thumbnail: the film is up all the same. */
  job = NewJob(&film);
  [[NSData dataWithBytes: jpeg length: sizeof jpeg] writeToFile: picture
                                                     atomically: NO];
  job.thumbnailPath = picture;
  Faults(@{ @"thumbnail": @[ @{ @"code": @403, @"reason": @"forbidden" } ] });
  outcome = Run(job, kUnit, nil);
  PASS(outcome.error == nil && [outcome.result.videoID length] > 0
         && [outcome.result.warnings count] == 1
         && [[outcome.result.warnings objectAtIndex: 0] code]
              == VEUploadErrorThumbnailRefused,
       "a refused thumbnail is a note; the film counts as uploaded");

  /* The film arrived, then the process ended before the thumbnail. */
  job = NewJob(&film);
  [[NSData dataWithBytes: jpeg length: sizeof jpeg] writeToFile: picture
                                                     atomically: NO];
  job.thumbnailPath = picture;
  NSMutableArray *drops = [NSMutableArray array];
  for (int i = 0; i < 50; i++)
    [drops addObject: @{ @"kind": @"drop" }];
  Faults(@{ @"thumbnail": drops });
  __block BOOL cancelled = NO;
  outcome = Run(job, kUnit, ^(VEUploader *uploader) {
    if (!cancelled && uploader.phase == VEUploaderPhaseWaiting)
      {
        cancelled = YES;
        [uploader cancel];
      }
  });
  PASS(outcome.error == nil && [outcome.result.videoID length] > 0,
       "Cancel after the film has arrived still tells its link");
  Faults(@{});

  VEUploadHTTP *http =
    [[[VEUploadHTTP alloc] initWithEndpoints: server.endpoints] autorelease];
  NSError *error = nil;
  BOOL final = YES;
  NSDictionary *video = [VEUploader stateOfVideo: outcome.result.videoID
                                         account: account
                                            http: http
                                           error: &error];
  NSString *sentence = [VEUploader sentenceForState: video final: &final];
  PASS([[video objectForKey: @"processingStatus"] isEqual: @"processing"]
         && !final && [sentence length] > 0,
       "after the upload YouTube is still processing, which is told");
  video = [VEUploader stateOfVideo: outcome.result.videoID account: account
                              http: http error: &error];
  [VEUploader sentenceForState: video final: &final];
  PASS([[video objectForKey: @"uploadStatus"] isEqual: @"processed"] && final,
       "and later that it is done");
  [server control: @{ @"processing": @[ @"rejected" ] }];
  video = [VEUploader stateOfVideo: outcome.result.videoID account: account
                              http: http error: &error];
  sentence = [VEUploader sentenceForState: video final: &final];
  PASS(final && [sentence rangeOfString: @"rejected"].location != NSNotFound,
       "a video that YouTube rejects is told as that");
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("Sending the film")
  server = [VEUploadTestServer startedServer];
  store = VEUploadTestStore();
  folder = [store.directory stringByAppendingString: @"-films"];
  VEUploadTestSetClient(kClient);
  account = [[VEUploadAccount alloc] initWithEndpoints: server.endpoints
                                                 store: store];
  PASS(VEUploadTestSignIn(account, @[ VEUploadScopeCaptions ]) == nil,
       "signed in at the stand-in");
  Plain();
  Interruptions();
  GoingOnLater();
  Refusals();
  Extras();
  [server stop];
  [[NSFileManager defaultManager] removeItemAtPath: store.directory error: NULL];
  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  END_SET("Sending the film")
  [pool release];
  return 0;
}
