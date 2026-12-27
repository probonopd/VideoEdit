/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The viewer's transport row: the timecode on the left, the play buttons in
 * the middle under the picture, the volume and Full Screen on the right.
 * Whatever the width, nothing covers the play buttons; what does not fit is
 * hidden, the volume first.
 * Needs DISPLAY: the controls are real AppKit views. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "ViewerController.h"
#import "VELook.h"
#import "VEViewerFrameView.h"

@interface ViewerController (TransportButtonAccess)
- (NSButton *)transportButtonWithTitle:(NSString *)title
                                action:(SEL)action
                               toolTip:(NSString *)toolTip
                                 width:(CGFloat)width;
@end

static BOOL ButtonsAreFree(ViewerController *viewer)
{
  NSRect buttons = NSZeroRect;
  for (NSString *key in @[ @"beginButton", @"backButton", @"playButton",
                           @"forwardButton", @"endButton" ])
    {
      NSRect frame = [[viewer valueForKey: key] frame];
      if (NSIntersectsRect(frame, buttons))
        return NO;
      buttons = NSUnionRect(buttons, frame);
    }
  for (NSString *key in @[ @"timeField", @"volumeSlider", @"fullscreenButton" ])
    {
      NSView *control = [viewer valueForKey: key];
      if (![control isHidden] && NSIntersectsRect([control frame], buttons))
        return NO;
    }
  return NSMinX(buttons) >= 0.0;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  ViewerController *viewer = [[ViewerController alloc] init];
  NSView *view = [viewer view];
  NSView *volume = [viewer valueForKey: @"volumeSlider"];
  NSView *time = [viewer valueForKey: @"timeField"];
  NSButton *play = [viewer valueForKey: @"playButton"];

  [view setFrameSize: NSMakeSize(900, 400)];
  PASS(![volume isHidden] && ![time isHidden],
       "a wide viewer shows the timecode and the volume slider");
  PASS(ButtonsAreFree(viewer), "and nothing covers the play buttons");
  NSView *speaker = [viewer valueForKey: @"speakerView"];
  PASS(![speaker isHidden] && NSMaxX([speaker frame]) < NSMinX([volume frame]),
       "a speaker says what the slider is for");
  PASS([[[viewer valueForKey: @"rangeField"] stringValue] length] > 0,
       "the viewer says that it shows the film");
  PASS(fabs(NSMidX([play frame]) - 450.0) <= 1.0,
       "Play is in the middle under the picture (%g)", NSMidX([play frame]));
  PASS([play image] != nil && [play imagePosition] == NSImageOnly
       && [[play title] length] > 0,
       "it shows an icon and still has a name");

  [view setFrameSize: NSMakeSize(480, 300)];
  PASS(ButtonsAreFree(viewer) && [volume isHidden] && ![time isHidden],
       "a narrower viewer gives up the volume slider first");
  [view setFrameSize: NSMakeSize(300, 300)];
  PASS(ButtonsAreFree(viewer) && [time isHidden], "then the timecode");

  [view setFrameSize: NSMakeSize(900, 400)];
  PASS(![volume isHidden] && ![time isHidden],
       "both come back when there is room again");

  VEViewerFrameView *picture = [viewer valueForKey: @"frameView"];
  PASS([picture.hint length] > 0, "an empty film says how to begin");

  {
    CGFloat narrow = [VELook timecode: @"00:00:11:11"
                                 font: [NSFont systemFontOfSize: 11]].size.width;
    CGFloat wide = [VELook timecode: @"00:00:44:44"
                               font: [NSFont systemFontOfSize: 11]].size.width;
    PASS(fabs(narrow - wide) < 0.6,
         "a running timecode keeps its width (%g and %g)", narrow, wide);
  }

  /* A translated title longer than the width a button was planned for
   * (German "Hinzufuegen" for Add) widens the button instead of being cut. */
  {
    NSButton *add = [viewer transportButtonWithTitle: @"Add the media to the film"
                                              action: NULL
                                             toolTip: nil
                                               width: 48];
    PASS(NSWidth([add frame]) >= [[add cell] cellSize].width,
         "a button is as wide as its title needs (%.1f for %.1f)",
         NSWidth([add frame]), [[add cell] cellSize].width);
    [add release];
  }

  [viewer shutdown];
  [viewer release];
  [arp release];
  return 0;
}
