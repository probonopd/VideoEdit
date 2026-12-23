/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The parts of the helper that need no model.
 */

extern "C" {
#import "SpeechTestSupport.h"
}
#import "Testing.h"

#include "../Engine/Lines.cpp"
#include "../Engine/Sound.cpp"
#include "../Engine/Stretches.cpp"

#include <cmath>

typedef std::vector<float> Sounds;

static void add(Sounds &sounds, double seconds, float probability)
{
  sounds.insert(sounds.end(), (size_t)std::lround(seconds / kFrameSeconds),
                probability);
}

static double seconds(size_t frames)
{
  return frames * kFrameSeconds;
}

static bool near(double a, double b)
{
  return std::fabs(a - b) < 0.05;
}

static std::vector<float> readAll(const std::string &path, double start,
                                  double length, bool *succeeded)
{
  Sound sound(path, start, length);
  std::vector<float> samples;
  while (sound.read(samples, 5000))
    ;
  *succeeded = sound.succeeded();
  return samples;
}

static double loudest(const std::vector<float> &samples, double from, double to)
{
  double most = 0;
  for (size_t i = from * 16000; i < to * 16000 && i < samples.size(); i++)
    most = std::max(most, (double)std::fabs(samples[i]));
  return most;
}

int main(void)
{
  @autoreleasepool
    {
      START_SET("stretches with speech")
        Sounds sounds;
        add(sounds, 2, 0.01f);
        PASS(speechStretches(sounds).empty(), "silence has none")
        add(sounds, 1, 0.9f);
        add(sounds, 0.2, 0.1f);
        add(sounds, 1, 0.9f);
        add(sounds, 1, 0.1f);
        add(sounds, 0.06, 0.9f);
        add(sounds, 1, 0.1f);
        add(sounds, 1, 0.4f);
        std::vector<Stretch> found = speechStretches(sounds);
        PASS(found.size() == 1 && near(seconds(found[0].begin), 2)
             && near(seconds(found[0].end), 4.2),
             "a short gap does not divide, a click is no speech, and what "
             "is doubtful does not begin any")
      END_SET("stretches with speech")

      START_SET("pieces")
        Sounds sounds;
        add(sounds, 8, 0.01f);
        Piece piece = firstPiece(sounds, false);
        PASS(!piece.found && seconds(piece.next) > 7
             && piece.next < sounds.size(),
             "silence is done with, except for its last moment")
        PASS(firstPiece(sounds, true).next == sounds.size(),
             "at the end all of it is")

        add(sounds, 3, 0.9f);
        piece = firstPiece(sounds, false);
        PASS(piece.found && piece.undecided, "more may follow")
        piece = firstPiece(sounds, true);
        PASS(piece.found && !piece.undecided
             && near(seconds(piece.sound.begin), 7.8)
             && piece.sound.end == sounds.size()
             && piece.next == sounds.size(), "with a margin before it")

        /* Pauses at 11 to 12, 23 to 24 and 30 to 30.4. */
        add(sounds, 1, 0.01f);
        add(sounds, 11, 0.9f);
        add(sounds, 1, 0.01f);
        add(sounds, 6, 0.9f);
        add(sounds, 0.4, 0.01f);
        add(sounds, 20, 0.9f);
        piece = firstPiece(sounds, false);
        PASS(!piece.undecided && near(seconds(piece.next), 23.5)
             && near(seconds(piece.sound.end), 23.2),
             "divided in the middle of the longest pause of the second half")

        Sounds restless;
        add(restless, 25, 0.95f);
        add(restless, 0.4, 0.6f);
        add(restless, 20, 0.95f);
        piece = firstPiece(restless, true);
        PASS(near(seconds(piece.next), 25.2) && piece.sound.end <= piece.next,
             "without a pause where speech is least likely")

        /* All of it is given to one piece, and never too much at once. */
        Sounds all;
        for (int i = 0; i < 400; i++)
          add(all, 0.1 + (i * 7919 % 97) / 20.0, i % 2 ? 0.9f : 0.05f);
        size_t speech = 0, given = 0;
        bool longest = true, forward = true;
        for (float p : all)
          speech += p > 0.5f;
        while (!all.empty())
          {
            piece = firstPiece(all, true);
            forward = forward && piece.next > 0;
            if (piece.next == 0)
              break;
            for (size_t i = piece.sound.begin; i < piece.sound.end; i++)
              given += all[i] > 0.5f;
            longest = longest
              && seconds(piece.sound.end - piece.sound.begin) < 29.1;
            all.erase(all.begin(), all.begin() + piece.next);
          }
        PASS(forward && longest, "never more than can be recognized at once")
        PASS(given >= speech * 0.98, "no speech is left out")
      END_SET("pieces")

      START_SET("lines of the helper")
        Fields fields = { "a\tb", "c\\n\n", "", "\xc3\xbc" };
        PASS(splitLine(joinFields(fields)) == fields, "fields come back")
        NSString *line = @(joinFields(fields).c_str());
        PASS([SRFieldsFromLine(line) isEqual:
                (@[ @"a\tb", @"c\\n\n", @"", @"\u00fc" ])],
             "the application reads them the same way")
        PASS(secondsText(3723.0456) == "3723.046"
             && secondsText(0) == "0.000", "seconds")
        PASS(near(secondsFromText("12.5"), 12.5)
             && secondsFromText("1,5") < 0 && secondsFromText("") < 0
             && secondsFromText("-1") < 0, "and back")
      END_SET("lines of the helper")

      START_SET("sound")
        /* A tone from 1 to 2 s, and one that begins only at 3 s. */
        NSString *path = TestPath(@"-ton: \u00e4 %d.mkv");
        OutputOf(@[ @"ffmpeg", @"-v", @"error", @"-f", @"lavfi", @"-i",
          (@"sine=f=440:r=44100:d=4,volume=enable='not(between(t,1,2))':"
           @"volume=0"), @"-ac", @"2",
          [@"file:" stringByAppendingString: path] ]);
        std::string name = [path fileSystemRepresentation];
        double length = 0;
        std::string message;
        PASS(soundLength(name, length, message) && near(length, 4),
             "the length of a file with a strange name")
        bool succeeded = false;
        std::vector<float> samples = readAll(name, 0, 0, &succeeded);
        PASS(succeeded && near(samples.size() / 16000.0, 4),
             "read to the end")
        PASS(loudest(samples, 0, 0.9) < 0.01
             && loudest(samples, 1.1, 1.9) > 0.05
             && loudest(samples, 2.1, 3.9) < 0.01, "the times are right")
        samples = readAll(name, 1.5, 1, &succeeded);
        PASS(succeeded && near(samples.size() / 16000.0, 1)
             && loudest(samples, 0, 0.4) > 0.05
             && loudest(samples, 0.6, 1) < 0.01, "a part of it")

        NSString *late = TestPath(@"late.mkv");
        OutputOf(@[ @"ffmpeg", @"-v", @"error", @"-f", @"lavfi", @"-i",
          @"color=s=64x64:r=10:d=5", @"-itsoffset", @"3", @"-f", @"lavfi",
          @"-i", @"sine=f=440:d=2", late ]);
        samples = readAll([late UTF8String], 0, 0, &succeeded);
        PASS(succeeded && near(samples.size() / 16000.0, 5)
             && loudest(samples, 0, 2.9) < 0.01
             && loudest(samples, 3.1, 4.9) > 0.05,
             "sound that begins later than the picture keeps its time")
        samples = readAll([late UTF8String], 2, 2, &succeeded);
        PASS(succeeded && near(samples.size() / 16000.0, 2)
             && loudest(samples, 0, 0.9) < 0.01
             && loudest(samples, 1.1, 1.9) > 0.05,
             "also in a range that begins before it")

        NSString *mute = TestPath(@"mute.mkv");
        OutputOf(@[ @"ffmpeg", @"-v", @"error", @"-f", @"lavfi", @"-i",
                    @"color=s=64x64:r=10:d=1", mute ]);
        PASS(!soundLength([mute UTF8String], length, message)
             && !message.empty(), "a file without sound")
        message = "";
        PASS(!soundLength("/nowhere.wav", length, message)
             && !message.empty(), "no file")
      END_SET("sound")
      RemoveTestFolder();
    }
  return 0;
}
