/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What is written down of keys and clicks while the screen is recorded,
 * and how shortcuts become captions. Plain typing must not be in there. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEInputEvents.h"
#include <unistd.h>

static VEInputEvent *Key(double time, NSString *key, VEKeyModifiers modifiers)
{
  VEInputEvent *event = [[VEInputEvent new] autorelease];
  event.time = time;
  event.key = key;
  event.modifiers = modifiers;
  return event;
}

static VEInputEvent *Click(double time, VEKeyModifiers modifiers)
{
  VEInputEvent *event = [[VEInputEvent new] autorelease];
  event.kind = VEInputEventClick;
  event.time = time;
  event.modifiers = modifiers;
  event.button = 1;
  event.x = 120;
  event.y = 45;
  return event;
}

static double Start(id caption)
{
  return ((VEKeyCaption *)caption).start;
}

static double End(id caption)
{
  return ((VEKeyCaption *)caption).end;
}

static NSArray<VEKeyCaption *> *Captions(NSArray<VEInputEvent *> *events)
{
  return [[[[VEInputEvents alloc] initWithEvents: events
    pictureSize: NSMakeSize(640, 480)] autorelease] keyCaptions];
}

static NSString *Texts(NSArray<VEKeyCaption *> *captions)
{
  return [[captions valueForKey: @"text"] componentsJoinedByString: @"|"];
}

static void CheckNotation(void)
{
  const VEKeyModifiers all = VEKeyModifierCommand | VEKeyModifierShift
    | VEKeyModifierOption | VEKeyModifierControl;
  PASS_EQUAL([VEInputEvent notationForKey: @"s" modifiers: all],
             @"\u2303\u2325\u21E7\u2318S",
             "modifiers in the order of the menus, the letter in upper case");
  PASS_EQUAL([VEInputEvent notationForKey: @"Return" modifiers: 0],
             @"\u21B5", "Return has its symbol");
  PASS_EQUAL([VEInputEvent notationForKey: @"space"
                                modifiers: VEKeyModifierCommand],
             @"\u2318\u2423", "so has Space");
  PASS_EQUAL([VEInputEvent notationForKey: @"F5"
                                modifiers: VEKeyModifierShift],
             @"\u21E7F5", "function keys are written as they are called");
  PASS_EQUAL([VEInputEvent notationForKey: @"plus"
                                modifiers: VEKeyModifierCommand],
             @"\u2318+", "signs as signs");
}

static void CheckTyping(void)
{
  BOOL typed = NO;
  for (NSString *key in @[ @"a", @"Z", @"5", @"at", @"space", @"KP_7",
                           @"udiaeresis", @"dead_acute", @"EuroSign" ])
    for (NSNumber *held in @[ @0, @(VEKeyModifierShift) ])
      if ([VEInputEvent mayRecordKey: key
                           modifiers: [held unsignedIntegerValue]])
        typed = YES;
  PASS(!typed, "nothing that types something is written down");
  PASS([VEInputEvent mayRecordKey: @"a" modifiers: VEKeyModifierCommand]
       && [VEInputEvent mayRecordKey: @"c" modifiers: VEKeyModifierControl]
       && [VEInputEvent mayRecordKey: @"Return" modifiers: 0]
       && [VEInputEvent mayRecordKey: @"Down" modifiers: 0]
       && [VEInputEvent mayRecordKey: @"F12" modifiers: 0],
       "shortcuts and named keys are");
}

static void CheckCaptions(void)
{
  NSArray *captions = Captions(@[ Key(1.0, @"c", VEKeyModifierCommand),
                                  Key(5.0, @"v", VEKeyModifierCommand) ]);
  PASS_EQUAL(Texts(captions), @"\u2318C|\u2318V", "a caption for each");
  PASS(Start(captions[0]) == 1.0 && End(captions[0]) == 2.5,
       "that stays for a second and a half");

  captions = Captions(@[ Key(1.0, @"c", VEKeyModifierCommand),
                         Key(1.8, @"v", VEKeyModifierCommand) ]);
  PASS([captions count] == 2 && End(captions[0]) == 1.8,
       "and gives way to the next");

  captions = Captions(@[ Key(1.0, @"z", VEKeyModifierCommand),
                         Key(1.4, @"z", VEKeyModifierCommand),
                         Key(2.0, @"z", VEKeyModifierCommand),
                         Key(9.0, @"z", VEKeyModifierCommand) ]);
  PASS_EQUAL(Texts(captions), @"\u2318Z \u00D73|\u2318Z",
             "the same one several times in a row is one with a count");
  PASS(End(captions[0]) == 3.5, "that stays after the last of them");

  captions = Captions(@[ Key(1.0, @"x", VEKeyModifierControl),
                         Key(1.2, @"s", VEKeyModifierControl) ]);
  PASS_EQUAL(Texts(captions), @"\u2303X  \u2303S",
             "what comes too quickly to be read shares one");

  captions = Captions(@[ Click(1.0, 0), Click(3.0, VEKeyModifierCommand) ]);
  PASS([captions count] == 1 && [[captions[0] text] hasPrefix: @"\u2318"],
       "a click has a caption when a modifier was held");
}

static void CheckFile(void)
{
  NSString *folder = NSTemporaryDirectory();
  NSString *live = [folder stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-events-%d", (int)getpid()]];
  NSString *final = [live stringByAppendingPathExtension: @"events"];
  NSArray *lines = @[
    [VEInputEvents headerForPictureSize: NSMakeSize(800, 600)],
    [Key(1000.5, @"s", VEKeyModifierCommand) line],
    [Click(1002.0, VEKeyModifierShift) line],
    [Key(1006.0, @"Tab", 0) line],      // during the pause
    [Key(1011.0, @"Return", 0) line], @"half a li" ];
  [[lines componentsJoinedByString: @"\n"]
    writeToFile: live atomically: NO encoding: NSUTF8StringEncoding
          error: NULL];
  NSArray *starts = @[ @1000.0, @1010.0 ];
  NSArray *lengths = @[ @5.0, @3.0 ];
  PASS([VEInputEvents convertLiveFile: live toFile: final starts: starts
                              lengths: lengths],
       "the times of the clock become times of the film");
  VEInputEvents *read = [VEInputEvents eventsWithContentsOfFile: final];
  NSArray<VEInputEvent *> *events = read.events;
  PASS([events count] == 3 && fabs(events[0].time - 0.5) < 1e-6
       && fabs(events[1].time - 2.0) < 1e-6
       && fabs(events[2].time - 6.0) < 1e-6,
       "without the pause and what was pressed in it");
  PASS(NSEqualSizes(read.pictureSize, NSMakeSize(800, 600)),
       "with the size of the picture");
  PASS(events[1].kind == VEInputEventClick && events[1].x == 120
       && events[1].y == 45 && events[1].button == 1
       && events[1].modifiers == VEKeyModifierShift
       && [[read clicks] count] == 1,
       "a click with its place");
  PASS([VEInputEvents eventsWithContentsOfFile: @"/etc/passwd"] == nil,
       "another file is none");
  [[NSFileManager defaultManager] removeItemAtPath: live error: NULL];
  [[NSFileManager defaultManager] removeItemAtPath: final error: NULL];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  CheckNotation();
  CheckTyping();
  CheckCaptions();
  CheckFile();
  [arp release];
  return 0;
}
