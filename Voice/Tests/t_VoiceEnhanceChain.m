/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Testing.h"
#import "VoiceEnhanceChain.h"
#import "VoiceEnhanceSettings.h"

static BOOL Has(NSString *text, NSString *part)
{
  return [text rangeOfString: part].location != NSNotFound;
}

static NSString *GraphIn(NSArray<NSString *> *arguments)
{
  return arguments[[arguments indexOfObject: @"-filter_complex"] + 1];
}

static NSString *GraphFor(VoiceEnhanceSettings *settings)
{
  VoiceEnhanceMeasurement stereo = { 1000, NO, 0.0 };
  return GraphIn([VoiceEnhanceChain argumentsToProcess: @"in"
    measurement: stereo settings: settings modelPath: @"/m/std.rnnn"
    outputPath: @"out"]);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  VoiceEnhanceSettings *medium = [VoiceEnhanceSettings defaultSettings];

  NSString *graph = GraphFor(medium);
  NSArray *order = @[ @"highpass", @"arnndn", @"sidechaingate", @"dynaudnorm",
                      @"acompressor", @"acrossover", @"ebur128" ];
  NSUInteger last = 0;
  BOOL ordered = YES;
  for (NSString *name in order)
    {
      NSUInteger place = [graph rangeOfString: name].location;
      ordered = ordered && place != NSNotFound && place > last;
      last = place;
    }
  PASS(ordered, "the stages come in their order");
  PASS([GraphIn([VoiceEnhanceChain argumentsToRead: @"in" streamIndex: 2
                                         outputPath: @"out"])
         hasPrefix: @"[0:a:2]"], "the chosen sound stream is used");
  PASS(!Has(graph, @"alimiter"), "the limiter waits for the gain");

  NSArray *filters = @[ @"highpass", @"arnndn", @"sidechaingate", @"dynaudnorm",
                        @"threshold=-20.000dB", @"acrossover" ];
  BOOL left = YES;
  for (NSInteger stage = 0; stage < (NSInteger)[filters count]; stage++)
    left = left && Has(graph, filters[stage])
      && !Has(GraphFor([medium settingsWithStage: stage on: NO]),
              filters[stage]);
  PASS(left, "a stage that is switched off is not there");

  NSString *live = [VoiceEnhanceChain liveFilterForSettings: medium
                                                  modelPath: @"/m/std.rnnn"];
  PASS(Has(live, @"arnndn") && Has(live, @"alimiter")
       && !Has(live, @"ebur128"),
       "the live filter limits and does without the measurement");

  PASS_EQUAL([VoiceEnhanceChain escapedValue: @"/a:b,c'd"],
             @"/a\\\\:b\\,c\\\\\\'d", "a path is escaped for a filter graph");

  VoiceEnhanceMeasurement measured = { 0 };
  NSString *said = @"[volumedetect@sound @ 0x1] n_samples: 1274877\n"
    @"[volumedetect@sound @ 0x1] mean_volume: -20.5 dB\n"
    @"[volumedetect@difference @ 0x2] n_samples: 1274877\n"
    @"[volumedetect@difference @ 0x2] mean_volume: %@ dB\n";
  NSString *differ = [NSString stringWithFormat: said, @"-40.0"];
  NSString *same = [NSString stringWithFormat: said, @"-60.0"];
  PASS([VoiceEnhanceChain readSamplesInto: &measured fromText: differ]
       && measured.sampleCount == 1274877 && !measured.sidesAreEqual,
       "the length is read, and that the channels differ");
  PASS([VoiceEnhanceChain readSamplesInto: &measured fromText: same]
       && measured.sidesAreEqual, "or that they are the same");
  PASS([VoiceEnhanceChain readSamplesInto: &measured
                                 fromText: @"[v] n_samples: 0\n"]
       && measured.sampleCount == 0, "a file without a sample has none");
  PASS([VoiceEnhanceChain readLoudnessInto: &measured fromText:
          @"  Integrated loudness:\n    I:         -24.5 LUFS\n"
          @"    Threshold: -31.9 LUFS\n"] && measured.loudness == -24.5,
       "the loudness is read");
  PASS([VoiceEnhanceChain gainForMeasurement: measured settings: medium] == 8.5,
       "the gain leads to -16 LUFS");
  PASS([VoiceEnhanceChain gainForMeasurement: measured
          settings: [medium settingsWithStage: VoiceEnhanceStageLoudness
                                           on: NO]] == 0.0,
       "no gain without the Loudness stage");
  measured.loudness = -70.0;
  PASS([VoiceEnhanceChain gainForMeasurement: measured settings: medium] == 0.0,
       "silence is not raised");
  measured.loudness = -50.0;
  PASS([VoiceEnhanceChain gainForMeasurement: measured settings: medium] == 20.0,
       "the gain has a limit");
  PASS(![VoiceEnhanceChain readSamplesInto: &measured fromText: @"nothing"]
       && ![VoiceEnhanceChain readLoudnessInto: &measured fromText: @"nothing"],
       "a text without measurement is refused");

  [pool release];
  return 0;
}
