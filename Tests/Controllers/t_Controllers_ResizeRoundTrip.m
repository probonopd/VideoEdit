/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Making the main window wider and back again left the viewer's transport
 * row a pixel or two lower each time: sizes rounded on the way out were
 * not the ones rounded on the way back. A window resized to where it was
 * must lay out its views where they were. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MainWindowController.h"

/* Frames of all views below the given ones, in window coordinates. */
static NSArray *Frames(NSArray *views)
{
  NSMutableArray *frames = [NSMutableArray array];
  for (NSView *subview in views)
    {
      [frames addObject: [NSString stringWithFormat: @"%@ %@",
        NSStringFromClass([subview class]),
        NSStringFromRect([subview convertRect: [subview bounds]
                                       toView: nil])]];
      [frames addObjectsFromArray: Frames([subview subviews])];
    }
  return frames;
}

/* The first frame that differs, for the message. */
static NSString *FirstDifference(NSArray *before, NSArray *after)
{
  if ([before count] != [after count])
    return [NSString stringWithFormat: @"%lu views, then %lu",
      (unsigned long)[before count], (unsigned long)[after count]];
  for (NSUInteger i = 0; i < [before count]; i++)
    if (![[before objectAtIndex: i] isEqual: [after objectAtIndex: i]])
      return [NSString stringWithFormat: @"view %lu: %@ became %@",
        (unsigned long)i, [before objectAtIndex: i], [after objectAtIndex: i]];
  return @"none";
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  MainWindowController *controller = [[MainWindowController alloc] init];
  NSDocument *document = [[NSDocument alloc] init];
  [document addWindowController: controller];
  [controller showWindow: nil];
  NSWindow *window = [controller window];
  /* The window's own views: the theme adds a resize corner of its own
   * next to them, which is not the application's layout. */
  NSMutableArray *laidOut = [NSMutableArray array];
  for (NSView *view in [[window contentView] subviews])
    if ([view isKindOfClass: [NSSplitView class]]
        || [view isKindOfClass: [NSScrollView class]])
      [laidOut addObject: view];
  /* A window just put on screen is not yet the size it will keep: the
   * window manager gives its content a pixel more than it asked for.
   * Settle it first, so what follows compares one and the same size. */
  NSRect frame = [window frame];
  [window setFrame: NSMakeRect(NSMinX(frame), NSMinY(frame),
                               NSWidth(frame), NSHeight(frame) + 20)
           display: YES];
  [window setFrame: frame display: YES];
  NSSize settled = [[window contentView] frame].size;

  NSArray *before = Frames(laidOut);
  for (int step = 1; step <= 5; step++)
    {
      [window setFrame: NSMakeRect(NSMinX(frame), NSMinY(frame),
                                   NSWidth(frame) + step * 13,
                                   NSHeight(frame) + step * 7)
               display: YES];
      [window setFrame: frame display: YES];
    }
  NSArray *after = Frames(laidOut);
  PASS(NSEqualSizes(settled, [[window contentView] frame].size),
       "the window is the size it was (%.0fx%.0f)", settled.width,
       settled.height);
  PASS([before isEqual: after],
       "a window resized and back lays its views out where they were"
       " (content %.0fx%.0f: %s)", NSWidth([[window contentView] frame]),
       NSHeight([[window contentView] frame]),
       [FirstDifference(before, after) UTF8String]);

  NSView *viewer = [controller.viewerController view];
  CGFloat width = NSWidth([viewer frame]);
  [controller toggleInspector: nil];
  PASS(fabs(NSMaxX([viewer frame]) - NSWidth([[viewer superview] bounds]))
       < 1.0, "without the inspector the picture takes its place (%.0f of %.0f)",
       NSMaxX([viewer frame]), NSWidth([[viewer superview] bounds]));
  [window setFrame: NSMakeRect(NSMinX(frame), NSMinY(frame),
                               NSWidth(frame) + 30, NSHeight(frame))
           display: YES];
  [window setFrame: frame display: YES];
  [controller toggleInspector: nil];
  after = Frames(laidOut);
  PASS([before isEqual: after] && NSWidth([viewer frame]) == width,
       "and gives it back (%s)",
       [FirstDifference(before, after) UTF8String]);

  /* --- nothing collapses --- */
  id <NSSplitViewDelegate> panes = (id <NSSplitViewDelegate>)controller;
  NSSplitView *columns = (NSSplitView *)[viewer superview];
  NSSplitView *rows = (NSSplitView *)[columns superview];
  PASS([window contentMinSize].width >= 800.0
       && [window contentMinSize].height >= 400.0,
       "the window has a least size (%.0fx%.0f)",
       [window contentMinSize].width, [window contentMinSize].height);
  PASS([rows isKindOfClass: [NSSplitView class]]
       && [[rows subviews] count] == 2,
       "the line between picture and timeline can be dragged");
  CGFloat least = [panes splitView: columns constrainMinCoordinate: 0
                       ofSubviewAt: 0];
  PASS(least >= 200.0, "the library keeps room for its media (%.0f)", least);
  CGFloat most = [panes splitView: rows
           constrainMaxCoordinate: NSHeight([rows bounds]) ofSubviewAt: 0];
  PASS(NSHeight([rows bounds]) - most >= 140.0,
       "the timeline cannot be pushed out of the window (%.0f)",
       NSHeight([rows bounds]) - most);
  CGFloat timelineHeight = NSHeight([[rows subviews][1] frame]);
  [window setFrame: NSMakeRect(NSMinX(frame), NSMinY(frame),
                               NSWidth(frame), NSHeight(frame) + 60)
           display: YES];
  PASS(NSHeight([[rows subviews][1] frame]) == timelineHeight,
       "a higher window gives the height to the picture");

  [document close];
  [document release];
  [controller release];
  [arp release];
  return 0;
}
