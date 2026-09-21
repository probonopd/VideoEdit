/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The mixer showed two sliders per track without saying which one sets
 * the volume and which the balance. Each column needs a heading above it,
 * and each slider a tooltip. Needs DISPLAY: the panel is a real window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "VEMixerPanel.h"
#import "VERecoveryStore.h"

static NSTextField *LabelWithText(NSView *view, NSString *text)
{
  for (NSView *sub in [view subviews])
    if ([sub isKindOfClass: [NSTextField class]]
        && [[(NSTextField *)sub stringValue] isEqualToString: text])
      return (NSTextField *)sub;
  return nil;
}

/* The sliders of the first track row, in order: volume, balance. */
static NSArray *FirstRowSliders(NSView *view)
{
  NSMutableArray *sliders = [NSMutableArray array];
  CGFloat top = -1.0;
  for (NSView *sub in [view subviews])
    if ([sub isKindOfClass: [NSSlider class]])
      top = MAX(top, NSMinY([sub frame]));
  for (NSView *sub in [view subviews])
    if ([sub isKindOfClass: [NSSlider class]] && NSMinY([sub frame]) == top)
      [sliders addObject: sub];
  [sliders sortUsingComparator: ^NSComparisonResult(NSView *a, NSView *b) {
    return NSMinX([a frame]) < NSMinX([b frame]) ? NSOrderedAscending
                                                 : NSOrderedDescending;
  }];
  return sliders;
}

static BOOL IsCenteredOver(NSView *label, NSView *control)
{
  return label != nil && control != nil
    && fabs(NSMidX([label frame]) - NSMidX([control frame])) < 0.5
    && NSMinY([label frame]) > NSMaxY([control frame]);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-mixer-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];

  VEMixerPanel *mixer = [VEMixerPanel sharedPanel];
  [mixer showForDocument: document];
  NSView *content = [[mixer window] contentView];
  NSArray *sliders = FirstRowSliders(content);
  PASS([sliders count] == 2, "the first track row has two sliders");

  NSTextField *volume = LabelWithText(content, @"Volume");
  NSTextField *balance = LabelWithText(content, @"Balance");
  PASS(IsCenteredOver(volume, [sliders count] > 0 ? sliders[0] : nil),
       "\"Volume\" heads the first slider column");
  PASS(IsCenteredOver(balance, [sliders count] > 1 ? sliders[1] : nil),
       "\"Balance\" heads the second one");
  PASS([sliders count] == 2
       && [[sliders[0] toolTip] isEqualToString: @"Volume"]
       && [[sliders[1] toolTip] isEqualToString: @"Balance"],
       "and the sliders say what they set when the pointer rests on them");

  [[mixer window] orderOut: nil];
  [document close];
  [arp release];
  return 0;
}
