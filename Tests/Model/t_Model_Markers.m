/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VETimelineMarker: its defaults, copies and
 * saved form, and that a marker owns what it keeps - a marker that
 * released objects it never retained corrupted the heap as soon as one
 * was added to a project. Run with NSZombieEnabled to see the difference.  */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimelineMarker.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VETimelineMarker *marker =
    [VETimelineMarker markerWithTime: 2.5 label: @"Take 2" color: nil];
  PASS(marker.time == 2.5, "a marker keeps its time");
  PASS_EQUAL(marker.label, @"Take 2", "and its label");
  PASS([marker.uniqueID length] > 0, "and has an identity");

  VETimelineMarker *plain = [[VETimelineMarker alloc] init];
  PASS_EQUAL(plain.label, @"", "a fresh marker has an empty label");
  PASS(plain.color != nil, "and a colour to draw it in");
  PASS(![plain.uniqueID isEqual: marker.uniqueID],
       "every marker has its own identity");

  VETimelineMarker *copy = [[plain copy] autorelease];
  PASS(copy.time == plain.time && [copy.label isEqual: plain.label],
       "a copy carries the same values");
  PASS(![copy.uniqueID isEqual: plain.uniqueID],
       "but is a marker of its own");

  NSDictionary *saved = [marker serializedRepresentation];
  VETimelineMarker *loaded =
    [VETimelineMarker markerWithSerializedRepresentation: saved];
  PASS(loaded.time == marker.time
       && [loaded.label isEqual: marker.label]
       && [loaded.uniqueID isEqual: marker.uniqueID],
       "a saved marker comes back unchanged");
  PASS(loaded.color != nil, "with its colour");

  /* Markers are created and let go constantly while a project is edited;
   * anything they do not own must not be released with them. */
  PASS_RUNS(({
    for (int i = 0; i < 200; i++)
      {
        VETimelineMarker *m = [VETimelineMarker markerWithTime: i
                                                         label: @"x"
                                                         color: nil];
        [m release];
        VETimelineMarker *n = [[VETimelineMarker alloc] init];
        [[n copy] release];
        [n release];
      }
  }), "markers can be created and released without corrupting the heap");

  [plain release];
  [marker release];
  [loaded release];
  [arp release];
  return 0;
}
