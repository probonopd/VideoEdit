/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for the marker commands (SPEC 9): markers are
 * added, renamed, moved and removed through the command stack, so every
 * change can be undone, and the timeline answers which marker comes next
 * or previous for the playhead. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VEEditingCommands.h"

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-9) && (v_ < w_ + 1e-9), \
            "%s (got %.6f want %.6f)", desc, v_, w_); } while (0)

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- adding --- */
  VETimeline *tl = [VETimeline new];
  VEAddMarkerCommand *add =
    [[VEAddMarkerCommand alloc] initWithTimeline: tl
                                            time: 4.0
                                           label: @"Chorus"];
  PASS([add execute] == YES, "a marker is added at the playhead");
  PASS([tl.markers count] == 1, "the timeline holds it");
  VETimelineMarker *marker = tl.markers[0];
  PASS_NEAR(marker.time, 4.0, "at the time it was added");
  PASS_EQUAL(marker.label, @"Chorus", "with its label");

  [add undo];
  PASS([tl.markers count] == 0, "undo takes it away again");
  [add redo];
  PASS([tl.markers count] == 1 && [tl.markers[0].uniqueID
                                    isEqual: marker.uniqueID],
       "redo brings back the same marker");

  /* --- renaming --- */
  VERenameMarkerCommand *rename =
    [[VERenameMarkerCommand alloc] initWithTimeline: tl
                                           markerID: marker.uniqueID
                                              label: @"Refrain"];
  PASS([rename execute] == YES, "a marker is renamed");
  PASS_EQUAL([tl markerWithID: marker.uniqueID].label, @"Refrain",
             "the new label is on the marker");
  [rename undo];
  PASS_EQUAL([tl markerWithID: marker.uniqueID].label, @"Chorus",
             "undo brings back the old label");

  /* --- moving --- */
  VEMoveMarkerCommand *move =
    [[VEMoveMarkerCommand alloc] initWithTimeline: tl
                                         markerID: marker.uniqueID
                                           toTime: 9.5];
  PASS([move execute] == YES, "a marker is dragged to another time");
  PASS_NEAR([tl markerWithID: marker.uniqueID].time, 9.5, "it sits there");
  [move undo];
  PASS_NEAR([tl markerWithID: marker.uniqueID].time, 4.0,
            "undo puts it back");

  /* --- removing --- */
  VERemoveMarkerCommand *remove =
    [[VERemoveMarkerCommand alloc] initWithTimeline: tl
                                           markerID: marker.uniqueID];
  PASS([remove execute] == YES, "a marker is removed");
  PASS([tl.markers count] == 0, "it is gone");
  [remove undo];
  PASS([tl.markers count] == 1
       && [tl.markers[0].uniqueID isEqual: marker.uniqueID]
       && [tl.markers[0].label isEqual: @"Chorus"],
       "undo restores it unchanged");

  /* --- commands refuse markers that are not there --- */
  VERemoveMarkerCommand *ghost =
    [[VERemoveMarkerCommand alloc] initWithTimeline: tl markerID: @"ghost"];
  PASS(ghost.isValid == NO, "removing a marker that is gone is refused");
  VERenameMarkerCommand *ghostName =
    [[VERenameMarkerCommand alloc] initWithTimeline: tl
                                           markerID: @"ghost"
                                              label: @"x"];
  PASS(ghostName.isValid == NO, "renaming a marker that is gone is refused");

  /* --- finding the next and previous marker for the playhead --- */
  [[[VEAddMarkerCommand alloc] initWithTimeline: tl time: 1.0
                                          label: @"Intro"] execute];
  [[[VEAddMarkerCommand alloc] initWithTimeline: tl time: 12.0
                                          label: @"End"] execute];
  PASS_EQUAL([tl markerAfterTime: 0.0].label, @"Intro",
             "the first marker follows the start");
  PASS_EQUAL([tl markerAfterTime: 4.0].label, @"End",
             "the marker at the playhead is not its own next one");
  PASS([tl markerAfterTime: 12.0] == nil, "nothing follows the last marker");
  PASS_EQUAL([tl markerBeforeTime: 12.0].label, @"Chorus",
             "the previous marker is the one before the playhead");
  PASS([tl markerBeforeTime: 1.0] == nil,
       "nothing comes before the first marker");

  NSArray<VETimelineMarker *> *ordered = [tl markersInTimeOrder];
  PASS([ordered count] == 3
       && [ordered[0].label isEqual: @"Intro"]
       && [ordered[1].label isEqual: @"Chorus"]
       && [ordered[2].label isEqual: @"End"],
       "markers can be read in time order");

  /* --- markers survive saving and loading --- */
  VETimeline *reloaded = [VETimeline timelineWithSerializedRepresentation:
                           [tl serializedRepresentation]];
  PASS([[reloaded markersInTimeOrder] count] == 3,
       "markers are part of the saved project");

  [arp release];
  return 0;
}
