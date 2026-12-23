/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * How the application deals with its helper: most of it with a stand-in,
 * and what needs no model with the one that was built.
 */

#import "Testing.h"
#import "SpeechTestSupport.h"

#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>

static SRModel *theModel = nil;

static NSString *SoundNamed(NSString *name)
{
  NSString *path = TestPath(name);
  [@"" writeToFile: path atomically: NO encoding: NSUTF8StringEncoding
             error: NULL];
  return path;
}

static SRRecognizer *Recognizer(Listener *listener)
{
  SRRecognizer *recognizer =
    [[[SRRecognizer alloc] initWithModel: theModel] autorelease];
  recognizer.delegate = listener;
  return recognizer;
}

static Listener *Run(NSString *name)
{
  Listener *listener = [[Listener new] autorelease];
  SRRecognizer *recognizer = Recognizer(listener);
  NSError *error = nil;
  if (![recognizer startWithFile: SoundNamed(name) error: &error])
    NSLog(@"%@", error);
  PASS(recognizer.isRunning && listener->ends == 0, "%s begins",
       [name UTF8String]);
  WaitUntil(^{ return (BOOL)(listener->ends > 0); });
  WaitSeconds(0.1);
  PASS(listener->ends == 1 && !recognizer.isRunning, "and ends once");
  return listener;
}

static NSArray *Job(void)
{
  return [[NSString stringWithContentsOfFile: TestPath(@"engine/job")
    encoding: NSUTF8StringEncoding error: NULL]
    componentsSeparatedByString: @"\n"];
}

/* The process of the stand-in. */
static pid_t HelperProcess(void)
{
  return [[NSString stringWithContentsOfFile: TestPath(@"engine/pid")
    encoding: NSUTF8StringEncoding error: NULL] intValue];
}

/* A process that has ended but was not collected counts as gone. */
static BOOL IsGone(pid_t process)
{
  if (kill(process, 0) != 0)
    return YES;
  NSString *state = OutputOf(@[ @"ps", @"-o", @"stat=", @"-p",
    [NSString stringWithFormat: @"%d", (int)process] ]);
  return state == nil || [state hasPrefix: @"Z"];
}

/* What an application would do that is killed while it recognizes. */
static int Victim(const char *folder, BOOL paused)
{
  [SRRecognizer setEngineFolder: @(folder)];
  Listener *listener = [Listener new];
  SRRecognizer *recognizer = Recognizer(listener);
  if (![recognizer startWithFile: TestPath(@"slow") error: NULL])
    return 1;
  WaitUntil(^{ return (BOOL)([listener->segments count] > 0); });
  if (paused)
    [recognizer pause];
  puts("ready");
  fflush(stdout);
  WaitSeconds(60.0);
  return 0;
}

static BOOL HelperDiesWithApplication(NSString *tool, BOOL paused)
{
  int input, output;
  char answer[6] = "";
  SoundNamed(@"slow");
  pid_t victim = SRStartProgram(tool, @[ paused ? @"paused" : @"running",
    TestFolder(), theModel.path ], &input, &output);
  ssize_t got = read(output, answer, 5);
  pid_t helper = HelperProcess();
  BOOL lived = got == 5 && helper > 0 && !IsGone(helper);
  kill(victim, SIGKILL);
  waitpid(victim, NULL, 0);
  close(input);
  close(output);
  return lived && WaitUntil(^{ return IsGone(helper); });
}

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      struct SRModelEntry entry = { "trial", "Trial", 4, "" };
      theModel = [[SRModel alloc] initWithEntry: &entry];
      if (argc == 4)
        {
          /* In the folder of the test that has started this. */
          [SRModel setWhisperFolder:
            [@(argv[3]) stringByDeletingLastPathComponent]];
          chdir(argv[2]);
          [SRRecognizer class];
          NSString *folder = @(argv[2]);
          NSString *sound = [folder stringByAppendingPathComponent: @"slow"];
          symlink([sound fileSystemRepresentation],
                  [TestPath(@"slow") fileSystemRepresentation]);
          return Victim([[folder stringByAppendingPathComponent: @"engine"]
                          fileSystemRepresentation], argv[1][0] == 'p');
        }

      NSString *tool = [[[NSFileManager defaultManager] currentDirectoryPath]
        stringByAppendingPathComponent: @"obj/t_SpeechRecognizer"];
      NSFileManager *files = [NSFileManager defaultManager];
      NSString *engine = TestPath(@"engine");
      [files createDirectoryAtPath: engine withIntermediateDirectories: YES
                        attributes: nil error: NULL];
      [files copyItemAtPath: @"stand-in-helper.sh"
                     toPath: [engine stringByAppendingPathComponent:
                                       @"speech-helper"] error: NULL];
      [SRModel setWhisperFolder: TestPath(@"Whisper")];
      [SRModel setOwnFolder: TestPath(@"Own")];
      NSError *error = nil;

      START_SET("what is missing")
        [SRRecognizer setEngineFolder: TestPath(@"none")];
        PASS(![SRRecognizer isAvailable], "without a helper it is not there")
        [SRRecognizer setEngineFolder: engine];
        PASS([SRRecognizer isAvailable], "with one it is")

        Listener *listener = [[Listener new] autorelease];
        SRRecognizer *recognizer = Recognizer(listener);
        PASS(![recognizer startWithFile: SoundNamed(@"good") error: &error]
             && [error code] == SRErrorNoModel && !recognizer.isRunning,
             "without a model")
        [files createDirectoryAtPath: TestPath(@"Own")
         withIntermediateDirectories: YES attributes: nil error: NULL];
        [@"ggml" writeToFile: TestPath(@"Own/ggml-trial.bin") atomically: NO
                    encoding: NSUTF8StringEncoding error: NULL];
        PASS(![recognizer startWithFile: TestPath(@"nothing") error: &error]
             && [error code] == SRErrorUnreadableSound, "without a file")
        WaitSeconds(0.1);
        PASS(listener->ends == 0, "the delegate hears nothing of it")
      END_SET("what is missing")

      START_SET("a run")
        Listener *listener = Run(@"good");
        PASS(listener->error == nil && [listener->segments count] == 2,
             "two sentences")
        SRSegment *segment = listener->segments[0];
        PASS_EQUAL_TO(segment.text, @"Hallo,\tWelt.", "its text");
        PASS_EQUAL_TO([segment.words valueForKey: @"text"],
                      (@[ @"Hallo,", @"Welt." ]), "its words, without spaces");
        PASS(segment.start == 1.25 && segment.words[1].end == 1.5
             && segment.words[0].confidence == 0.75, "its times")
        PASS_EQUAL_TO(segment.language, @"de", "its language");
        PASS_EQUAL_TO(listener->language, @"de", "the language is told");
        PASS([[listener->progress lastObject] doubleValue] == 3.0
             && listener->total == 100.0, "and how far it is")
        listener = Run(@"many");
        PASS(listener->error == nil && [listener->segments count] == 2000,
             "nothing is lost when much comes at once")
      END_SET("a run")

      START_SET("the job")
        NSString *whole = @"with a\ttab and \u00fc good";
        Listener *listener = Run(whole);
        PASS(listener->error == nil, "a strange name")
        NSArray *job = Job();
        PASS([job containsObject: @"priority\tbackground"], "in background")
        PASS([[job componentsJoinedByString: @"\n"]
               rangeOfString: @"\nrange"].location == NSNotFound, "all of it")

        listener = [[Listener new] autorelease];
        SRRecognizer *recognizer = Recognizer(listener);
        recognizer.ranges = @[ @[ @1.5, @2 ], @[ @10, @0.0001 ],
                               @[ @20, @0.25 ] ];
        recognizer.language = @"de";
        recognizer.vocabulary = @[ @"Gershwin", @"GNUstep" ];
        recognizer.threads = 3;
        recognizer.inBackground = NO;
        [recognizer startWithFile: SoundNamed(@"good") error: NULL];
        WaitUntil(^{ return (BOOL)(listener->ends > 0); });
        job = Job();
        for (NSString *line in @[ @"range\t1.500\t2.000", @"range\t20.000\t0.250",
               @"language\tde", @"threads\t3", @"priority\tnormal" ])
          PASS([job containsObject: line], "%s", [line UTF8String]);
        PASS([[job componentsJoinedByString: @"\n"]
               rangeOfString: @"vocabulary\tGershwin, GNUstep"].location
               != NSNotFound, "the names to expect")
        PASS([[job componentsJoinedByString: @"\n"]
               rangeOfString: @"range\t10"].location == NSNotFound,
             "a range of nothing is left out")

        listener = [[Listener new] autorelease];
        recognizer = Recognizer(listener);
        recognizer.ranges = @[];
        PASS([recognizer startWithFile: SoundNamed(@"slow") error: NULL]
             && listener->ends == 0, "when nothing is wanted")
        WaitUntil(^{ return (BOOL)(listener->ends > 0); });
        PASS(listener->ends == 1 && listener->error == nil
             && [listener->segments count] == 0, "nothing is done")
      END_SET("the job")

      START_SET("mishaps")
        PASS([Run(@"crash")->error code] == SRErrorFailed, "a crash")
        PASS([Run(@"cut")->error code] == SRErrorFailed, "half a line")
        PASS([Run(@"quiet")->error code] == SRErrorFailed,
             "an end without a word")
        PASS([Run(@"rubbish")->error code] == SRErrorFailed,
             "what is not understood")
        PASS([Run(@"latin")->error code] == SRErrorFailed, "no UTF-8")
        PASS([Run(@"unreadable")->error code] == SRErrorUnreadableSound,
             "a file without sound")
        PASS([Run(@"nomodel")->error code] == SRErrorNoModel,
             "a broken model")
      END_SET("mishaps")

      START_SET("pause and cancel")
        Listener *listener = [[Listener new] autorelease];
        SRRecognizer *recognizer = Recognizer(listener);
        [recognizer startWithFile: SoundNamed(@"slow") error: NULL];
        WaitUntil(^{ return (BOOL)([listener->segments count] > 2); });
        pid_t helper = HelperProcess();
        [recognizer pause];
        PASS(recognizer.isPaused && recognizer.isRunning, "it pauses")
        WaitSeconds(0.5);
        NSUInteger count = [listener->segments count];
        WaitSeconds(1.0);
        PASS([listener->segments count] == count, "nothing comes meanwhile")
        [recognizer resume];
        WaitUntil(^{ return (BOOL)([listener->segments count] > count + 2); });
        PASS([listener->segments count] > count + 2
             && !recognizer.isPaused, "it goes on")
        [recognizer cancel];
        count = [listener->segments count];
        PASS(listener->ends == 0 && recognizer.isRunning,
             "the end is not told inside of -cancel")
        WaitUntil(^{ return (BOOL)(listener->ends > 0); });
        WaitSeconds(0.3);
        PASS(listener->ends == 1 && [listener->error code] == SRErrorCancelled
             && [listener->segments count] == count,
             "but after it, once, and nothing follows")
        PASS(WaitUntil(^{ return IsGone(helper); }), "the helper is gone")

        listener = [[Listener new] autorelease];
        recognizer = Recognizer(listener);
        [recognizer startWithFile: SoundNamed(@"slow") error: NULL];
        WaitUntil(^{ return (BOOL)([listener->segments count] > 0); });
        helper = HelperProcess();
        [recognizer pause];
        [recognizer cancel];
        WaitUntil(^{ return (BOOL)(listener->ends > 0); });
        PASS([listener->error code] == SRErrorCancelled
             && WaitUntil(^{ return IsGone(helper); }),
             "cancelled during a pause")

        listener = [[Listener new] autorelease];
        listener->onSegment = [^(SRRecognizer *each) { [each cancel]; } copy];
        recognizer = Recognizer(listener);
        [recognizer startWithFile: SoundNamed(@"slow") error: NULL];
        WaitUntil(^{ return (BOOL)(listener->ends > 0); });
        PASS([listener->segments count] == 1
             && [listener->error code] == SRErrorCancelled,
             "cancelled by its delegate")

        listener = [[Listener new] autorelease];
        @autoreleasepool
          {
            recognizer = [[SRRecognizer alloc] initWithModel: theModel];
            recognizer.delegate = listener;
            [recognizer startWithFile: SoundNamed(@"slow") error: NULL];
            WaitUntil(^{ return (BOOL)([listener->segments count] > 0); });
            [recognizer release];
          }
        helper = HelperProcess();
        PASS(WaitUntil(^{ return IsGone(helper); }),
             "released while it works, the helper ends")
        PASS(listener->ends == 0, "and nothing is told")
      END_SET("pause and cancel")

      START_SET("the application is gone")
        PASS(HelperDiesWithApplication(tool, NO), "while it works")
        PASS(HelperDiesWithApplication(tool, YES), "during a pause")
      END_SET("the application is gone")

      START_SET("the real helper")
        [SRRecognizer setEngineFolder: EngineFolder()];
        PASS([SRRecognizer isAvailable], "it works on this processor")
        NSString *path = [EngineFolder() stringByAppendingPathComponent:
                                           @"speech-helper"];
        PASS_EQUAL_TO(OutputOf(@[ path, @"--libraries" ]), @"",
                      "each of its libraries can be loaded");
        OutputOf(@[ @"ffmpeg", @"-v", @"error", @"-f", @"lavfi", @"-i",
                    @"sine=d=1", TestPath(@"tone.wav") ]);
        Listener *listener = [[Listener new] autorelease];
        SRRecognizer *recognizer = Recognizer(listener);
        [recognizer startWithFile: TestPath(@"tone.wav") error: NULL];
        WaitUntil(^{ return (BOOL)(listener->ends > 0); });
        PASS([listener->error code] == SRErrorNoModel
             && [[listener->error userInfo][SRErrorDetailKey]
                  rangeOfString: @"ggml-trial"].location != NSNotFound,
             "a file that is no model")
        listener = Run(@"empty.wav");
        PASS([listener->error code] == SRErrorUnreadableSound,
             "a file that is no sound")
      END_SET("the real helper")

      [theModel release];
      RemoveTestFolder();
    }
  return 0;
}
