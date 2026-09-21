/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The viewer's transport row was laid out once; in a narrow viewer the
 * timecode, the volume slider and Full Screen slid over the play buttons.
 * Whatever the width, the controls on the right must start to the right of
 * the buttons on the left; what does not fit is hidden, the volume first.
 * Needs DISPLAY: the controls are real AppKit views. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "ViewerController.h"

@interface ViewerController (TransportButtonAccess)
- (NSButton *)transportButtonWithTitle:(NSString *)title
                                action:(SEL)action
                               toolTip:(NSString *)toolTip
                                 width:(CGFloat)width;
@end

/* Leftmost x of the visible controls of the right cluster. */
static CGFloat RightClusterStart(ViewerController *viewer)
{
  CGFloat start = CGFLOAT_MAX;
  for (NSString *key in @[ @"timeField", @"volumeSlider", @"fullscreenButton" ])
    {
      NSView *control = [viewer valueForKey: key];
      if (![control isHidden])
        start = MIN(start, NSMinX([control frame]));
    }
  return start;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  ViewerController *viewer = [[ViewerController alloc] init];
  NSView *view = [viewer view];
  NSView *endButton = [viewer valueForKey: @"endButton"];
  NSView *volume = [viewer valueForKey: @"volumeSlider"];

  [view setFrameSize: NSMakeSize(900, 400)];
  PASS(![volume isHidden], "a wide viewer shows the volume slider");
  PASS(RightClusterStart(viewer) >= NSMaxX([endButton frame]),
       "and nothing on the right covers the play buttons");

  [view setFrameSize: NSMakeSize(400, 300)];
  PASS(RightClusterStart(viewer) >= NSMaxX([endButton frame]),
       "a narrow viewer keeps the right controls off the play buttons"
       " (%.1f >= %.1f)", RightClusterStart(viewer),
       NSMaxX([endButton frame]));
  PASS([volume isHidden], "by hiding the volume slider");

  [view setFrameSize: NSMakeSize(900, 400)];
  PASS(![volume isHidden], "which comes back when there is room again");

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
