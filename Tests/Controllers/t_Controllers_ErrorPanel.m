/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Errors are shown in plain words, with what the machine said kept
 * behind a Details button for whoever needs it (SPEC 38). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VEErrorPanel.h"

/* Runs the panel and presses Escape once it is up, or closes it. */
@interface Impatient : NSObject
{
@public
  VEErrorPanel *panel;
  BOOL gaveUp;
  int shown;
}
@end

@implementation Impatient
/* A modal loop looks whether it was stopped after every event. A click is
 * one, a timer is not. */
- (void)wakeModalLoop
{
  [NSApp postEvent: [NSEvent otherEventWithType: NSApplicationDefined
                                       location: NSZeroPoint
                                  modifierFlags: 0
                                      timestamp: 0
                                   windowNumber: 0
                                        context: nil
                                        subtype: 0
                                          data1: 0
                                          data2: 0]
           atStart: NO];
}
- (void)pressEscape
{
  [NSApp postEvent: [NSEvent keyEventWithType: NSKeyDown
                                     location: NSZeroPoint
                                modifierFlags: 0
                                    timestamp: 0
                                 windowNumber: [[panel window] windowNumber]
                                      context: nil
                                   characters: @"\033"
                  charactersIgnoringModifiers: @"\033"
                                    isARepeat: NO
                                      keyCode: 9]
           atStart: NO];
}
- (void)closeWindow
{
  [[panel window] performClose: nil];
  [self wakeModalLoop];
}
/* How many are on screen; each is then dismissed. */
- (void)countPanels
{
  int now = 0;
  /* The list must not keep a panel longer than the application does. */
  @autoreleasepool
    {
      for (NSWindow *window in [NSApp windows])
        if ([window isVisible])
          now++;
    }
  if (now > shown)
    shown = now;
  [self performSelector: @selector(countPanels) withObject: nil
             afterDelay: 0.3 inModes: @[ NSModalPanelRunLoopMode ]];
  [[NSApp modalWindow] performClose: nil];
  [self wakeModalLoop];
}
- (void)giveUp
{
  gaveUp = YES;
  [NSApp stopModal];
  [self wakeModalLoop];
}
- (BOOL)endsWith:(SEL)action
{
  NSArray *modes = @[ NSModalPanelRunLoopMode ];
  gaveUp = NO;
  [self performSelector: action withObject: nil afterDelay: 0.3 inModes: modes];
  [self performSelector: @selector(giveUp) withObject: nil afterDelay: 5.0
                inModes: modes];
  [panel runModal];
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  return !gaveUp;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VEErrorPanel *panel =
    [[VEErrorPanel alloc] initWithMessage: @"The video could not be opened."
                              explanation: @"The file may be damaged or in "
                                            "an unsupported format."
                                   detail: @"avformat_open_input() failed"];
  PASS([panel detailsVisible] == NO, "the technical detail is out of the way");
  PASS([[panel window] isVisible] == NO, "and the panel is not up yet");

  [panel toggleDetails: nil];
  PASS([panel detailsVisible] == YES, "Details brings it out");
  PASS([[panel detailText] rangeOfString: @"avformat_open_input"].location
         != NSNotFound,
       "and it says what the machine said (%s)",
       [[panel detailText] UTF8String]);
  CGFloat expanded = NSHeight([[panel window] frame]);
  [panel toggleDetails: nil];
  PASS([panel detailsVisible] == NO, "and puts it away again");
  PASS(NSHeight([[panel window] frame]) < expanded,
       "the panel is smaller without it");
  [panel release];

  /* An error carries the words for all three parts. */
  NSError *underlying =
    [NSError errorWithDomain: @"MLT" code: 7
                    userInfo: @{ NSLocalizedDescriptionKey:
                                   @"producer could not be created" }];
  NSError *error =
    [NSError errorWithDomain: @"VEMediaEngineErrorDomain" code: 2
                    userInfo: @{
      NSLocalizedDescriptionKey: @"The film could not be rendered.",
      NSLocalizedRecoverySuggestionErrorKey:
        @"The media may have moved since the project was saved.",
      NSUnderlyingErrorKey: underlying }];

  VEErrorPanel *fromError = [[VEErrorPanel alloc] initWithError: error];
  PASS_EQUAL([fromError messageText], @"The film could not be rendered.",
             "the message is what the error says");
  PASS_EQUAL([fromError explanationText],
             @"The media may have moved since the project was saved.",
             "the explanation is the recovery suggestion");
  PASS([[fromError detailText] rangeOfString: @"producer could not be created"]
         .location != NSNotFound,
       "and the detail carries what went wrong underneath");
  [fromError release];

  /* Without any technical detail there is nothing to expand. */
  VEErrorPanel *plain =
    [[VEErrorPanel alloc] initWithMessage: @"Nothing to export."
                              explanation: @"The film is empty."
                                   detail: nil];
  PASS([plain canShowDetails] == NO,
       "a panel without detail offers no Details button");
  [plain release];

  /* Exactly what a failed import builds, which crashed once. */
  {
    NSString *detail = [@[ @"/tmp/a.mp4: The media could not be opened.",
                           @"/tmp/b.mov: The media could not be opened." ]
                          componentsJoinedByString: @"\n"];
    VEErrorPanel *importPanel =
      [[VEErrorPanel alloc]
          initWithMessage: @"2 files could not be imported."
              explanation: @"They may be damaged or in a format "
                            "VideoEdit cannot read."
                   detail: detail];
    PASS(importPanel != nil && [importPanel canShowDetails],
         "the panel a failed import builds comes up");
    [importPanel release];

    VEErrorPanel *empty =
      [[VEErrorPanel alloc] initWithMessage: @"Something went wrong."
                                explanation: nil
                                     detail: nil];
    PASS(empty != nil, "and one without explanation or detail");

    /* A long file name and a list stay inside the panel, line by line. */
    NSString *name = [@"" stringByPaddingToLength: 140
                                       withString: @"Holiday_with_mum_"
                                  startingAtIndex: 0];
    VEErrorPanel *list = [[[VEErrorPanel alloc]
      initWithMessage: [name stringByAppendingString: @" could not be read."]
          explanation: [name stringByAppendingString:
                         @": empty\nshort.mp4: empty\nAll others are there."]
               detail: nil] autorelease];
    NSView *content = [[list window] contentView];
    BOOL inside = YES, listed = NO;
    for (NSView *view in [content subviews])
      {
        if (NSMaxX([view frame]) > NSWidth([content bounds])
            || NSMinY([view frame]) < 0.0
            || NSMaxY([view frame]) > NSHeight([content bounds]))
          inside = NO;
        if ([view isKindOfClass: [NSTextField class]]
            && [[(NSTextField *)view stringValue]
                 hasSuffix: @"\nshort.mp4: empty\nAll others are there."])
          listed = YES;
      }
    PASS(inside, "long names are broken rather than cut off");
    PASS(listed, "and every file of a list has a line of its own");

    /* The sentence of the engine for a file that is gone, once cut off. */
    VEErrorPanel *wide = [[[VEErrorPanel alloc]
      initWithMessage: @"The media service avformat could not open "
        "/home/someone/Videos/Holiday 2026/Wednesday on the beach.mp4 and "
        "nothing can be shown."
          explanation: @"" detail: nil] autorelease];
    BOOL whole = NO;
    for (NSView *view in [[[wide window] contentView] subviews])
      if ([view isKindOfClass: [NSTextField class]])
        {
          NSSize needed = [[(NSTextField *)view cell] cellSize];
          whole = NSWidth([view frame]) >= needed.width
            && NSHeight([view frame]) >= needed.height;
        }
    PASS(whole, "a long first line is shown to its end");

    Impatient *user = [[Impatient new] autorelease];
    user->panel = wide;
    PASS([user endsWith: @selector(pressEscape)], "Escape closes the panel");
    PASS([user endsWith: @selector(closeWindow)],
         "and so does the button in its title bar");
    /* Two errors at once come one after the other. */
    [VEErrorPanel presentMessage: @"One" explanation: nil detail: nil];
    [VEErrorPanel presentMessage: @"Two" explanation: nil detail: nil];
    user->shown = 0;
    [user performSelector: @selector(countPanels) withObject: nil
               afterDelay: 1.0 inModes: @[ NSModalPanelRunLoopMode ]];
    [[NSRunLoop currentRunLoop] runUntilDate:
      [NSDate dateWithTimeIntervalSinceNow: 0.5]];
    PASS(user->shown == 1,
         "two errors do not pile up (%d at once)", user->shown);
    [empty release];
  }

  [arp release];
  return 0;
}
