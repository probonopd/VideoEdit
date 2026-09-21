/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Clips from several cameras that recorded the same moment are put in
 * step by their sound (multicam): the same noise heard 0.7 s later by
 * the second camera must come out as 0.7 s, and two recordings of
 * different rooms must not be matched with any confidence. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "../../Engine/VEAudioSync.h"
#import "VETestFixtures.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSError *error = nil;
  const double rate = 8000.0;

  NSData *first = [VEAudioSync monoSamplesOfFile: VETestNoiseWAV(42, 0.0)
                                            from: 0.0
                                        duration: 6.0
                                      sampleRate: rate
                                           error: &error];
  PASS(first != nil && fabs([first length] / 4.0 / rate - 6.0) < 0.05,
       "the sound of a file is read as samples (%.2f s, %s)",
       [first length] / 4.0 / rate,
       error ? [[error localizedDescription] UTF8String] : "-");

  NSData *later = [VEAudioSync monoSamplesOfFile: VETestNoiseWAV(42, 0.7)
                                            from: 0.0
                                        duration: 6.0
                                      sampleRate: rate
                                           error: NULL];
  double offset = 0.0, confidence = 0.0;
  BOOL found = [VEAudioSync offsetOfSamples: later
                          relativeToSamples: first
                                 sampleRate: rate
                                     offset: &offset
                                 confidence: &confidence];
  PASS(found && fabs(offset - 0.7) < 1.0 / rate * 2,
       "the second camera heard it 0.7 s later (%.4f s)", offset);
  PASS(confidence > 0.5, "and is sure of it (%.2f)", confidence);

  [VEAudioSync offsetOfSamples: first
             relativeToSamples: later
                    sampleRate: rate
                        offset: &offset
                    confidence: &confidence];
  PASS(fabs(offset + 0.7) < 1.0 / rate * 2,
       "the other way round it is 0.7 s earlier (%.4f s)", offset);

  NSData *elsewhere = [VEAudioSync monoSamplesOfFile: VETestNoiseWAV(7, 0.0)
                                                from: 0.0
                                            duration: 6.0
                                          sampleRate: rate
                                               error: NULL];
  [VEAudioSync offsetOfSamples: elsewhere
             relativeToSamples: first
                    sampleRate: rate
                        offset: &offset
                    confidence: &confidence];
  PASS(confidence < 0.2,
       "two different rooms are not taken for the same (%.2f)", confidence);

  PASS([VEAudioSync monoSamplesOfFile: @"/nonexistent/file.wav"
                                 from: 0.0
                             duration: 1.0
                           sampleRate: rate
                                error: &error] == nil
       && error != nil,
       "a file that cannot be read is an error, not silence");

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
