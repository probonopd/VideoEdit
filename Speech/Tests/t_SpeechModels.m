/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Testing.h"
#import "SpeechTestSupport.h"

#include <signal.h>
#include <stdio.h>
#include <sys/time.h>
#include <unistd.h>

static NSFileManager *Files(void)
{
  return [NSFileManager defaultManager];
}

static NSString *Address(int port, NSString *folder)
{
  return [NSString stringWithFormat: @"http://127.0.0.1:%d/%@/", port, folder];
}

static NSArray *Requests(void)
{
  NSString *log = [NSString stringWithContentsOfFile: TestPath(@"log")
    encoding: NSUTF8StringEncoding error: NULL];
  NSMutableArray *lines =
    [[[log componentsSeparatedByString: @"\n"] mutableCopy] autorelease];
  [lines removeObject: @""];
  [@"" writeToFile: TestPath(@"log") atomically: NO
          encoding: NSUTF8StringEncoding error: NULL];
  return lines;
}

static Listener *Download(SRModel *model, int port, NSString *folder)
{
  [SRModel setBaseAddress: Address(port, folder)];
  Listener *listener = [[Listener new] autorelease];
  SRDownload *download = [model downloadWithDelegate: listener];
  PASS(listener->ends == 0, "the end is never told while it is started")
  WaitUntil(^{ return (BOOL)(listener->ends > 0); });
  WaitSeconds(0.1);
  PASS(listener->ends == 1, "the end is told once")
  [download cancel];
  return listener;
}

int main(void)
{
  @autoreleasepool
    {
      NSString *whisper = TestPath(@"Whisper/Models");
      NSString *own = TestPath(@"Own/Speech Models");
      [SRModel setWhisperFolder: whisper];
      [SRModel setOwnFolder: own];

      START_SET("the list")
        NSArray<SRModel *> *all = [SRModel allModels];
        PASS([all count] >= 20, "there are models")
        PASS([[NSSet setWithArray: [all valueForKey: @"identifier"]] count]
             == [all count]
             && [[NSSet setWithArray: [all valueForKey: @"name"]] count]
             == [all count], "each has its own name")
        BOOL complete = YES;
        for (SRModel *model in all)
          complete = complete && [model.checksum length] == 64
            && model.size > 30000000 && [model.name length] > 0
            && [[model.address scheme] isEqualToString: @"https"]
            && [[SRModel modelWithIdentifier: model.identifier]
                 isEqual: model];
        PASS(complete, "each has a size, a checksum and a safe address")
        PASS([SRModel modelWithIdentifier: @"base.en"].isEnglishOnly
             && ![SRModel modelWithIdentifier: @"base"].isEnglishOnly,
             "English only")
        PASS([SRModel modelWithIdentifier: @"gigantic"] == nil, "no such one")
        PASS([SRModel recommendedModel] != nil
             && ![SRModel recommendedModel].isEnglishOnly, "one is suggested")
      END_SET("the list")

      /* Small ones for all that follows. */
      NSMutableData *data = [NSMutableData dataWithLength: 300000];
      unsigned char *bytes = [data mutableBytes];
      for (int i = 0; i < 300000; i++)
        bytes[i] = (unsigned char)(i * 31 + i / 256);
      [data writeToFile: TestPath(@"served") atomically: NO];
      NSString *checksum = SRChecksumOfFile(TestPath(@"served"), NULL);
      struct SRModelEntry entry = { "trial", "Trial", 300000,
                                    [checksum UTF8String] };
      struct SRModelEntry damaged = { "damaged", "Damaged", 300000,
                                      "0000000000000000000000000000000000000"
                                      "000000000000000000000000000" };
      struct SRModelEntry endless = { "endless", "Endless",
                                      1ULL << 62, [checksum UTF8String] };
      SRModel *model = [[[SRModel alloc] initWithEntry: &entry] autorelease];
      NSString *inOwn = [own stringByAppendingPathComponent:
                                                    @"ggml-trial.bin"];
      NSString *inWhisper = [whisper stringByAppendingPathComponent:
                                                    @"ggml-trial.bin"];
      NSString *part = [inOwn stringByAppendingString: @".part"];

      START_SET("where they are")
        PASS(!model.isInstalled && model.path == nil, "nowhere")
        PASS_EQUAL_TO(model.destination, inOwn,
                      "without Whisper a download goes to the own folder");
        PASS(![Files() fileExistsAtPath: whisper],
             "asking does not make Whisper's folder")
        [Files() createDirectoryAtPath: whisper withIntermediateDirectories: YES
                            attributes: nil error: NULL];
        PASS_EQUAL_TO(model.destination, inWhisper, "with it, to Whisper's");

        [[data subdataWithRange: NSMakeRange(0, 1000)]
          writeToFile: inWhisper atomically: NO];
        PASS(!model.isInstalled, "half a file is no model")
        PASS_EQUAL_TO(model.destination, inOwn,
                      "and is left to the one who writes it");
        [data writeToFile: inWhisper atomically: NO];
        PASS_EQUAL_TO(model.path, inWhisper, "a model of Whisper is used");
        PASS(model.isSharedWithWhisper && !model.canBeRemoved, "and is shared")
        NSError *error = nil;
        PASS(![model remove: &error] && [error code] == SRErrorNotOurs
             && [Files() fileExistsAtPath: inWhisper], "and never removed")
        [Files() removeItemAtPath: TestPath(@"Whisper") error: NULL];
      END_SET("where they are")

      START_SET("download")
        int input, output, port = 0;
        [[NSData data] writeToFile: TestPath(@"log") atomically: NO];
        pid_t server = SRStartProgram(@"/usr/bin/env",
          @[ @"python3", @"standin.py", TestPath(@"served"),
             TestPath(@"log") ], &input, &output);
        FILE *answer = fdopen(output, "r");
        PASS(server > 0 && fscanf(answer, "%d", &port) == 1, "the stand-in")

        Listener *listener = Download(model, port, @"good");
        PASS(listener->error == nil && model.isInstalled, "a model arrives")
        PASS([[NSData dataWithContentsOfFile: inOwn] isEqual: data]
             && ![Files() fileExistsAtPath: part], "complete, under its name")
        PASS([[listener->progress lastObject] doubleValue] == 300000.0
             && listener->total == 300000.0, "progress goes to the end")
        PASS([Requests() count] == 1, "with one request")

        listener = Download(model, port, @"good");
        PASS(listener->error == nil && [Requests() count] == 0,
             "what is there is not fetched again")
        PASS(model.canBeRemoved && !model.isSharedWithWhisper, "it is ours")
        NSError *error = nil;
        PASS([model remove: &error] && !model.isInstalled, "and goes again")

        [[data subdataWithRange: NSMakeRange(0, 123456)]
          writeToFile: part atomically: NO];
        listener = Download(model, port, @"good");
        PASS(listener->error == nil && model.isInstalled
             && [[Requests() lastObject] hasSuffix: @"bytes=123456-"],
             "an interrupted one goes on where it stopped")
        [model remove: NULL];

        [[data subdataWithRange: NSMakeRange(0, 123456)]
          writeToFile: part atomically: NO];
        listener = Download(model, port, @"whole");
        PASS(listener->error == nil && model.isInstalled,
             "a server that knows no ranges sends all of it again")
        [model remove: NULL];
        Requests();

        listener = Download(model, port, @"breaks");
        PASS(listener->error == nil && model.isInstalled
             && [Requests() count] == 3, "a broken connection is taken up")
        [model remove: NULL];

        listener = Download(model, port, @"missing");
        PASS([listener->error code] == SRErrorDownload && !model.isInstalled
             && [[listener->error localizedDescription] length] > 0,
             "a model the server does not have")
        [Files() removeItemAtPath: part error: NULL];
        listener = Download(model, port, @"short");
        PASS([listener->error code] == SRErrorDownload && !model.isInstalled,
             "an answer that is too short")
        [Files() removeItemAtPath: part error: NULL];

        SRModel *other = [[[SRModel alloc] initWithEntry: &damaged]
                           autorelease];
        listener = Download(other, port, @"good");
        PASS([listener->error code] == SRErrorDownload && !other.isInstalled
             && ![Files() fileExistsAtPath: [other.destination
                    stringByAppendingString: @".part"]],
             "a wrong checksum: nothing stays")
        Requests();

        other = [[[SRModel alloc] initWithEntry: &endless] autorelease];
        listener = Download(other, port, @"good");
        PASS([listener->error code] == SRErrorNoSpace
             && [Requests() count] == 0, "too large for the disk")

        [SRModel setBaseAddress: Address(port, @"slow")];
        listener = [[Listener new] autorelease];
        SRDownload *download = [model downloadWithDelegate: listener];
        Listener *second = [[Listener new] autorelease];
        WaitUntil(^{ return (BOOL)([Files() fileExistsAtPath: part]); });
        SRDownload *twice = [model downloadWithDelegate: second];
        WaitUntil(^{ return (BOOL)(second->ends > 0
          && [[listener->progress lastObject] doubleValue] > 0.0); });
        NSDate *begin = [NSDate date];
        [download cancel];
        WaitUntil(^{ return (BOOL)(listener->ends > 0); });
        PASS([second->error code] == SRErrorDownload,
             "it is not fetched twice at the same time")
        PASS([listener->error code] == SRErrorCancelled
             && -[begin timeIntervalSinceNow] < 15.0,
             "cancelled while nothing arrives")
        PASS([[Files() attributesOfItemAtPath: part error: NULL] fileSize]
             == 50000, "what has arrived stays")
        PASS([download.model isEqual: twice.model], "of the same model")

        Listener *stopped = [[Listener new] autorelease];
        download = [model downloadWithDelegate: stopped];
        WaitUntil(^{ return (BOOL)([[stopped->progress lastObject]
                                     doubleValue] > 0.0); });
        [download cancel];
        Listener *anew = [[Listener new] autorelease];
        twice = [model downloadWithDelegate: anew];
        WaitSeconds(1.5);
        PASS(anew->ends == 0,
             "after Cancel it can be downloaded again at once")
        [twice cancel];
        WaitUntil(^{ return (BOOL)(anew->ends > 0 && stopped->ends > 0); });

        listener = [[Listener new] autorelease];
        listener->onProgress = nil;
        @autoreleasepool
          {
            [model downloadWithDelegate: listener];
          }
        [SRModel setBaseAddress: Address(port, @"good")];
        WaitSeconds(1.0);
        PASS(listener->ends == 0, "one that nobody kept says nothing")

        [Files() createDirectoryAtPath: whisper withIntermediateDirectories: YES
                            attributes: nil error: NULL];
        listener = Download(model, port, @"good");
        PASS(listener->error == nil && model.canBeRemoved,
             "a download into Whisper's folder is ours")
        PASS_EQUAL_TO(model.path, inWhisper, "it is there");
        [Files() removeItemAtPath: inWhisper error: NULL];
        [data writeToFile: inWhisper atomically: NO];
        struct timeval times[2] = { { 1000000000, 0 }, { 1000000000, 0 } };
        utimes([inWhisper fileSystemRepresentation], times);
        PASS(!model.canBeRemoved, "until Whisper has put another one there")

        kill(-server, SIGTERM);
        fclose(answer);
        close(input);
      END_SET("download")

      [SRModel setBaseAddress: nil];
      [SRModel setWhisperFolder: nil];
      PASS([[SRModel whisperFolder] hasSuffix: @"Whisper/Models"],
           "the folder the Whisper application uses")
      RemoveTestFolder();
    }
  return 0;
}
