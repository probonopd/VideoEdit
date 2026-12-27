/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The timeline can be made easier to read (SPEC 41): the text on clips
 * grows with the preference, and with high contrast clips are drawn dark
 * with a bright outline instead of in their usual colours. Needs
 * DISPLAY: the view sits in a real window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimelineView.h"
#import "VETimelineLayout.h"
#import "VEPreferences.h"
#import "VEPreferencesPanel.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"

static NSColor *pixelInClip(VETimelineView *view, VEClip *clip)
{
  NSRect rect = [view.layout clipRectForClip: clip
                                     inTrack: [view.project.timeline mainTrack]];
  [view display];
  [view lockFocus];
  NSBitmapImageRep *rep =
    [[[NSBitmapImageRep alloc] initWithFocusedViewRect: [view bounds]]
      autorelease];
  [view unlockFocus];
  /* Low in the clip, clear of its label and thumbnail; the picture may
   * have more pixels than the view has points. */
  double scale = [rep pixelsWide] / NSWidth([view bounds]);
  NSInteger x = (NSInteger)(NSMidX(rect) * scale);
  NSInteger y = (NSInteger)((NSMaxY(rect) - 8) * scale);
  return [[rep colorAtX: x y: y]
           colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}

static id findControl(NSView *view, Class kind, NSString *text)
{
  if ([view isKindOfClass: kind])
    {
      if ([view isKindOfClass: [NSPopUpButton class]]
          ? [(NSPopUpButton *)view indexOfItemWithTitle: text] >= 0
          : [[(NSButton *)view title] isEqualToString: text])
        return view;
    }
  NSMutableArray *inside = [NSMutableArray arrayWithArray: [view subviews]];
  if ([view isKindOfClass: [NSTabView class]])
    for (NSTabViewItem *item in [(NSTabView *)view tabViewItems])
      [inside addObject: [item view]];
  for (NSView *sub in inside)
    {
      id found = findControl(sub, kind, text);
      if (found != nil)
        return found;
    }
  return nil;
}

static double brightness(NSColor *c)
{
  return ([c redComponent] + [c greenComponent] + [c blueComponent]) / 3.0;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  VEPreferences *preferences = [VEPreferences sharedPreferences];
  [preferences resetToDefaults];

  VEProject *project = [[VEProject new] autorelease];
  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceOut = 8.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  NSWindow *window =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 300)
                                styleMask: NSBorderlessWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: NO];
  VETimelineView *view =
    [[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 800, 300)];
  [window setContentView: view];
  view.project = project;
  [view reloadData];
  [window orderFront: nil];

  PASS([[view clipLabelFont] pointSize] == 9.0,
       "clips are labelled in small text (%g)",
       [[view clipLabelFont] pointSize]);
  preferences.timelineTextSize = 14.0;
  PASS([[view clipLabelFont] pointSize] == 14.0,
       "and in larger text when that is preferred (%g)",
       [[view clipLabelFont] pointSize]);

  NSColor *usual = pixelInClip(view, clip);
  preferences.highContrast = YES;
  PASS([view needsDisplay], "a change of look redraws the timeline");
  NSColor *strong = pixelInClip(view, clip);
  PASS(brightness(usual) > 0.25 && brightness(strong) < 0.1,
       "with high contrast a clip is dark instead of coloured "
       "(%.2f against %.2f)", brightness(strong), brightness(usual));

  /* --- both are set in the Preferences --- */
  [preferences resetToDefaults];
  VEPreferencesPanel *panel = [VEPreferencesPanel sharedPanel];
  NSView *content = [[panel window] contentView];
  NSPopUpButton *sizes = findControl(content, [NSPopUpButton class], @"Large");
  NSButton *contrastBox =
    findControl(content, [NSButton class], @"High Contrast Timeline");
  PASS(sizes != nil && contrastBox != nil,
       "the Preferences offer a text size and high contrast");
  [sizes selectItemWithTitle: @"Large"];
  [contrastBox setState: NSOnState];
  [panel apply: nil];
  PASS(preferences.timelineTextSize > 9.0 && preferences.highContrast,
       "and choosing them changes the timeline (%g)",
       preferences.timelineTextSize);

  [preferences resetToDefaults];
  [view release];
  [window release];
  [arp release];
  return 0;
}
