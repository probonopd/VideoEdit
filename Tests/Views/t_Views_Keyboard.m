/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The timeline's keys work like in other editors (SPEC 42): the arrow
 * keys walk the playhead frame by frame and a second at a time with
 * shift, up and down jump from edit to edit, and holding alt turns the
 * left and right arrows into clip selection. Needs DISPLAY: the view sits
 * in a real window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimelineView.h"
#import "VETimelineLayout.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VEClip.h"

@interface KeyDelegate : NSObject <VETimelineViewDelegate>
{
@public
  NSUInteger nextEdits;
  NSUInteger previousEdits;
  NSMutableArray *pressed;
}
@end

@implementation KeyDelegate
- (void)timelineViewDidRequestNextEdit:(id)view
{
  (void)view;
  nextEdits++;
}
- (void)timelineViewDidRequestPreviousEdit:(id)view
{
  (void)view;
  previousEdits++;
}
- (void)timelineView:(id)view requestMute:(BOOL)on ofTrackWithID:(NSString *)trackID
{
  (void)view;
  [pressed addObject: @[ @"M", trackID, @(on) ]];
}
- (void)timelineView:(id)view requestSolo:(BOOL)on ofTrackWithID:(NSString *)trackID
{
  (void)view;
  [pressed addObject: @[ @"S", trackID, @(on) ]];
}
@end

static NSEvent *keyEvent(VETimelineView *view, unichar key, NSUInteger mods)
{
  NSString *characters = [NSString stringWithCharacters: &key length: 1];
  return [NSEvent keyEventWithType: NSKeyDown
                          location: NSZeroPoint
                     modifierFlags: mods
                         timestamp: 0
                      windowNumber: [[view window] windowNumber]
                           context: nil
                        characters: characters
       charactersIgnoringModifiers: characters
                         isARepeat: NO
                           keyCode: 0];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEProject *project = [[VEProject new] autorelease];
  project.settings.fps = 25.0;
  VEClip *first = [VEClip clipWithAssetID: @"asset"];
  first.sourceOut = 4.0;
  VEClip *second = [VEClip clipWithAssetID: @"asset"];
  second.sourceOut = 4.0;
  [project.timeline appendClipsToMain: @[ first, second ]];
  [first release];
  [second release];

  NSWindow *window =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 300)
                                styleMask: NSBorderlessWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: YES];
  VETimelineView *view =
    [[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 800, 300)];
  [window setContentView: view];
  view.project = project;
  KeyDelegate *delegate = [KeyDelegate new];
  view.delegate = delegate;

  double frame = 1.0 / 25.0;

  view.playheadTime = 1.0;
  [view keyDown: keyEvent(view, NSRightArrowFunctionKey, 0)];
  PASS(fabs(view.playheadTime - (1.0 + frame)) < 1e-9,
       "the right arrow moves the playhead one frame on (%g)",
       view.playheadTime);
  [view keyDown: keyEvent(view, NSLeftArrowFunctionKey, 0)];
  PASS(fabs(view.playheadTime - 1.0) < 1e-9,
       "and the left arrow one frame back (%g)", view.playheadTime);

  [view keyDown: keyEvent(view, NSRightArrowFunctionKey, NSShiftKeyMask)];
  PASS(fabs(view.playheadTime - 2.0) < 1e-9,
       "with shift it is a second at a time (%g)", view.playheadTime);

  /* The playhead never walks off the front of the film. */
  view.playheadTime = 0.0;
  [view keyDown: keyEvent(view, NSLeftArrowFunctionKey, 0)];
  PASS(view.playheadTime == 0.0, "the playhead stops at the start");

  [view keyDown: keyEvent(view, NSDownArrowFunctionKey, 0)];
  PASS(delegate->nextEdits == 1, "the down arrow goes to the next edit");
  [view keyDown: keyEvent(view, NSUpArrowFunctionKey, 0)];
  PASS(delegate->previousEdits == 1,
       "and the up arrow to the one before it");

  /* Alt keeps the old meaning: walking through the clips. */
  view.selectedClipIDs = @[];
  [view keyDown: keyEvent(view, NSRightArrowFunctionKey,
                          NSAlternateKeyMask)];
  PASS([view.selectedClipIDs count] == 1,
       "alt and the right arrow select a clip");

  /* --- Tab goes through the buttons of the tracks --- */
  delegate->pressed = [NSMutableArray array];
  [window makeFirstResponder: view];
  /* The titles' row is above it and has the eye alone. */
  NSString *top = [[[view.layout tracksTopToBottom] objectAtIndex: 1] uniqueID];
  [view keyDown: keyEvent(view, NSTabCharacter, 0)];
  [view keyDown: keyEvent(view, NSTabCharacter, 0)];
  [view keyDown: keyEvent(view, ' ', 0)];
  [view keyDown: keyEvent(view, NSTabCharacter, 0)];
  [view keyDown: keyEvent(view, NSCarriageReturnCharacter, 0)];
  [view keyDown: keyEvent(view, NSBackTabCharacter, NSShiftKeyMask)];
  [view keyDown: keyEvent(view, ' ', 0)];
  NSArray *wanted = @[ @[ @"M", top, @YES ], @[ @"S", top, @YES ],
                       @[ @"M", top, @YES ] ];
  PASS_EQUAL(delegate->pressed, wanted,
             "Tab reaches M and S, Space and Return press them");
  [view keyDown: keyEvent(view, NSBackTabCharacter, NSShiftKeyMask)];
  [view keyDown: keyEvent(view, NSBackTabCharacter, NSShiftKeyMask)];
  [view keyDown: keyEvent(view, ' ', 0)];
  PASS([delegate->pressed count] == 3, "before them Space is for the film");
  for (int i = 0; i < 20 && [window firstResponder] == view; i++)
    [view keyDown: keyEvent(view, NSTabCharacter, 0)];
  PASS([window firstResponder] != view, "and after the last Tab goes on");

  [view release];
  [window release];
  [delegate release];
  [arp release];
  return 0;
}
