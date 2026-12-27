/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Every track has a header at the left of the timeline carrying its name
 * and its mute and solo buttons (SPEC 9/19). The header keeps its place
 * while the timeline is scrolled sideways, and the clips begin to its
 * right instead of underneath it. Needs DISPLAY: the view sits in a real
 * window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimelineView.h"
#import "VETimelineLayout.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"

static NSEvent *mouseEvent(VETimelineView *view, NSPoint p, NSEventType type)
{
  return [NSEvent mouseEventWithType: type
                            location: [view convertPoint: p toView: nil]
                       modifierFlags: 0
                           timestamp: 0
                        windowNumber: [[view window] windowNumber]
                             context: nil
                         eventNumber: 0
                          clickCount: 1
                            pressure: 1.0];
}

/* Stands in for the timeline controller, which does this with a command. */
@interface TrackSwitches : NSObject <VETimelineViewDelegate>
@end

@implementation TrackSwitches

- (void)timelineView:(id)view
         requestMute:(BOOL)mute
       ofTrackWithID:(NSString *)trackID
{
  [[view project].timeline trackWithID: trackID].muted = mute;
}

- (void)timelineView:(id)view
         requestSolo:(BOOL)solo
       ofTrackWithID:(NSString *)trackID
{
  [[view project].timeline trackWithID: trackID].soloed = solo;
}

- (void)timelineView:(id)view
       requestHidden:(BOOL)hidden
       ofTrackWithID:(NSString *)trackID
{
  [[view project].timeline trackWithID: trackID].hidden = hidden;
}

@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject new] autorelease];
  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceOut = 20.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  NSWindow *window =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300)
                                styleMask: NSBorderlessWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: YES];
  NSScrollView *scrollView =
    [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)];
  [scrollView setHasHorizontalScroller: YES];
  VETimelineView *view =
    [[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 3000, 300)];
  [scrollView setDocumentView: view];
  [window setContentView: scrollView];
  view.project = project;
  [view reloadData];

  VETimelineLayout *layout = view.layout;
  VETrack *main = project.timeline.mainTrack;

  PASS(layout.headerWidth > 0.0, "the timeline reserves a header column");
  PASS([layout xForTime: 0.0] == layout.headerWidth,
       "the film starts to the right of it");
  PASS([layout widthForDuration: 2.0]
         == [layout xForTime: 2.0] - [layout xForTime: 0.0],
       "a duration is a width, without the header in it");
  PASS(fabs([layout timeForX: [layout xForTime: 7.5]] - 7.5) < 1e-9,
       "times and positions convert back and forth");

  NSRect clipRect = [layout clipRectForClip: main.clips.firstObject
                                    inTrack: main];
  PASS(NSMinX(clipRect) >= layout.headerWidth,
       "and no clip is drawn underneath the header");

  /* The header stays where it is when the timeline scrolls sideways. */
  NSRect atOrigin = [view headerRectForTrack: main];
  PASS(NSMinX(atOrigin) == 0.0 && NSWidth(atOrigin) == layout.headerWidth,
       "the header sits at the left edge");
  [view scrollPoint: NSMakePoint(400.0, 0.0)];
  NSRect scrolled = [view headerRectForTrack: main];
  PASS(NSMinX(scrolled) == NSMinX([view visibleRect]),
       "and follows the visible area when scrolling (%g vs %g)",
       NSMinX(scrolled), NSMinX([view visibleRect]));
  [view scrollPoint: NSZeroPoint];

  /* Mute and solo are reachable in the header, and only there. */
  VETrack *hit = nil;
  NSPoint mutePoint = [view muteButtonRectForTrack: main].origin;
  mutePoint.x += 4;
  mutePoint.y += 4;
  PASS([view isMuteButtonAtPoint: mutePoint outTrack: &hit] && hit == main,
       "the mute button is in the header");

  TrackSwitches *switches = [[TrackSwitches alloc] init];
  view.delegate = switches;
  PASS(main.muted == NO, "a track starts unmuted");
  [view mouseDown: mouseEvent(view, mutePoint, NSLeftMouseDown)];
  [view mouseUp: mouseEvent(view, mutePoint, NSLeftMouseUp)];
  PASS(main.muted == YES, "clicking it mutes the track");
  [view mouseDown: mouseEvent(view, mutePoint, NSLeftMouseDown)];
  [view mouseUp: mouseEvent(view, mutePoint, NSLeftMouseUp)];
  PASS(main.muted == NO, "and clicking it again unmutes it");

  NSPoint soloPoint = [view soloButtonRectForTrack: main].origin;
  soloPoint.x += 4;
  soloPoint.y += 4;
  [view mouseDown: mouseEvent(view, soloPoint, NSLeftMouseDown)];
  [view mouseUp: mouseEvent(view, soloPoint, NSLeftMouseUp)];
  PASS(main.soloed == YES, "the solo button solos the track");
  [view mouseDown: mouseEvent(view, soloPoint, NSLeftMouseDown)];
  [view mouseUp: mouseEvent(view, soloPoint, NSLeftMouseUp)];

  /* Titles make no sound. */
  VETrack *titles = [project.timeline trackForKind: VETrackKindTitles];
  PASS(NSIsEmptyRect([view muteButtonRectForTrack: titles])
       && NSIsEmptyRect([view soloButtonRectForTrack: titles])
       && !NSIsEmptyRect([view muteButtonRectForTrack: main]),
       "a title track has nothing to mute");
  /* Titles are seen, music is not. */
  VETrack *music = [project.timeline trackForKind: VETrackKindMusic];
  PASS(!NSIsEmptyRect([view hideButtonRectForTrack: main])
       && NSIsEmptyRect([view hideButtonRectForTrack: music]),
       "a track with pictures can be hidden, music cannot");
  NSPoint hidePoint = [view hideButtonRectForTrack: titles].origin;
  hidePoint.x += 4;
  hidePoint.y += 4;
  [view mouseDown: mouseEvent(view, hidePoint, NSLeftMouseDown)];
  [view mouseUp: mouseEvent(view, hidePoint, NSLeftMouseUp)];
  PASS(titles.hidden && !main.hidden, "the eye hides its track");
  [view mouseDown: mouseEvent(view, hidePoint, NSLeftMouseDown)];
  [view mouseUp: mouseEvent(view, hidePoint, NSLeftMouseUp)];
  PASS(!titles.hidden, "and shows it again");
  NSString *mute = [view view: view stringForToolTip: 0 point: mutePoint
                     userData: NULL];
  NSString *solo = [view view: view stringForToolTip: 0 point: soloPoint
                     userData: NULL];
  PASS([mute hasPrefix: @"Mute"] && [solo hasPrefix: @"Solo"],
       "the tooltips say what M and S are");

  /* --- what a title clip is called --- */
  VEClip *words = [[VEClip titleClipWithText: @"The End"
                             durationSeconds: 3.0] autorelease];
  VEClip *still = [[VEClip clipWithAssetID: @"beach"] autorelease];
  still.frozen = YES;
  PASS([[view labelOfClip: still] hasPrefix: _(@"Freeze Frame")],
       "a freeze frame is told from the clip it was taken from");
  PASS_EQUAL([view labelOfClip: words], @"T: The End",
             "a title clip shows its text");
  words = [[VEClip titleClipWithText: @"Camera\nAnna\nBen"
                     durationSeconds: 3.0] autorelease];
  PASS_EQUAL([view labelOfClip: words], @"T: Camera\u2026",
             "one with several lines the first of them");
  words = [[VEClip titleClipWithText: @"\n Camera\n"
                     durationSeconds: 3.0] autorelease];
  PASS_EQUAL([view labelOfClip: words], @"T: Camera",
             "empty lines do not count");

  /* --- a clip whose file is gone --- */
  VEClip *film = main.clips.firstObject;
  NSPoint inside = NSMakePoint(NSMidX(clipRect), NSMidY(clipRect));
  PASS([view view: view stringForToolTip: 0 point: inside userData: NULL]
       == nil, "a clip that has its file has no tooltip");
  view.missingFiles = @{ film.uniqueID: @"/films/beach.mp4" };
  NSString *gone = [view view: view stringForToolTip: 0 point: inside
                     userData: NULL];
  PASS([gone rangeOfString: @"/films/beach.mp4"].length > 0,
       "one without names it");
  view.missingFiles = nil;

  /* A click in the header selects the track it belongs to, and a click
   * on the film still selects the clip under it. */
  NSPoint namePoint = NSMakePoint(NSMidX([view headerRectForTrack: main]),
                                  [layout yForTrack: main] + 4);
  [view mouseDown: mouseEvent(view, namePoint, NSLeftMouseDown)];
  [view mouseUp: mouseEvent(view, namePoint, NSLeftMouseUp)];
  PASS(view.currentTrack == main, "clicking a header makes its track current");

  NSPoint onClip = NSMakePoint(NSMidX(clipRect), NSMidY(clipRect));
  [view mouseDown: mouseEvent(view, onClip, NSLeftMouseDown)];
  [view mouseUp: mouseEvent(view, onClip, NSLeftMouseUp)];
  PASS([view.selectedClipIDs count] == 1,
       "and a click beside the header still selects the clip there");

  /* --- more tracks than there is room for --- */
  PASS(NSMinY([view rulerRect]) == 0.0
       && [view rowsTop] == [layout yForTrack: [[layout tracksTopToBottom]
                                                  firstObject]],
       "the ruler is right above the tracks (%s)",
       [NSStringFromRect([view rulerRect]) UTF8String]);
  for (int i = 0; i < 6; i++)
    [project.timeline addTrackOfKind: VETrackKindMusic
                           mediaType: VETrackMediaTypeAudio];
  [view reloadData];
  NSRect seen = [view visibleRect];
  [view scrollPoint: NSMakePoint(NSMinX(seen), 60.0)];
  seen = [view visibleRect];
  PASS(NSMinY(seen) > 0.0 && NSMinY([view rulerRect]) == NSMinY(seen),
       "and stays in sight when the rows are scrolled");
  NSPoint onRuler = NSMakePoint([layout xForTime: 2.0],
                                NSMinY([view rulerRect]) + 12);
  [view mouseDown: mouseEvent(view, onRuler, NSLeftMouseDown)];
  [view mouseUp: mouseEvent(view, onRuler, NSLeftMouseUp)];
  PASS(fabs(view.playheadTime - 2.0) < 1e-6 && [view.selectedClipIDs count] == 1,
       "where a click still moves the playhead (%g)", view.playheadTime);

  /* --- a clip on a track that is out of sight --- */
  VETrack *last = [[project.timeline tracks] lastObject];
  VEClip *hidden = [VEClip clipWithAssetID: @"none"];
  hidden.sourceOut = 2.0;
  [last addClip: hidden];
  [view reloadData];
  [view revealTrackOfClipWithID: hidden.uniqueID];
  seen = [view visibleRect];
  CGFloat top = [layout yForTrack: last];
  PASS(top >= [view rowsTop]
       && top + [layout rowHeightForTrack: last] <= NSMaxY(seen) + 0.5,
       "its track scrolls into sight");
  [view revealPlayhead];
  PASS(NSMinY([view visibleRect]) == NSMinY(seen),
       "and stays there when the film follows the playhead");
  [view revealTrackOfClipWithID: film.uniqueID];
  PASS([layout yForTrack: main] >= [view rowsTop],
       "one above it scrolls back out from below the ruler");
  [hidden release];

  view.delegate = nil;
  [switches release];
  [view release];
  [scrollView release];
  [window release];
  [arp release];
  return 0;
}
