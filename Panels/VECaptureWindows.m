/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptureWindows.h"
#import "VEXConnection.h"

#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xlib.h>
#include <X11/extensions/shape.h>
#include <math.h>

/* A window that is seen and clicked, but never the one that is typed into:
 * that stays the one that is being shown. */
@interface VEOverlayPanel : NSPanel
@end

@implementation VEOverlayPanel

- (BOOL)canBecomeKeyWindow
{
  return NO;
}

- (BOOL)canBecomeMainWindow
{
  return NO;
}

@end

NSPanel *VENewCapturePanel(NSSize size)
{
  NSPanel *panel = [[VEOverlayPanel alloc]
    initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
              styleMask: NSBorderlessWindowMask
                         | NSNonactivatingPanelMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  [panel setLevel: NSStatusWindowLevel];
  [panel setHidesOnDeactivate: NO];
  [panel setCanHide: NO];
  [panel setReleasedWhenClosed: NO];
  return panel;
}

unsigned long VEXWindowOf(NSWindow *window)
{
  void *device =
    [GSServerForWindow(window) windowDevice: [window windowNumber]];
  return (unsigned long)(uintptr_t)device;
}

NSSize VEPixelSizeOfWindow(NSWindow *window, VEXConnection *x)
{
  int left, top;
  unsigned int width = 0, height = 0, border, depth;
  Window root;
  [x beginCatchingErrors];
  XGetGeometry([x display], VEXWindowOf(window), &root, &left, &top, &width,
               &height, &border, &depth);
  if ([x endCatchingErrors] != 0)
    return [window frame].size;
  return NSMakeSize(width, height);
}

void VEMoveWindow(NSWindow *window, NSPoint pixel, VEXConnection *x)
{
  [x beginCatchingErrors];
  XMoveWindow([x display], VEXWindowOf(window), (int)pixel.x, (int)pixel.y);
  XRaiseWindow([x display], VEXWindowOf(window));
  [x endCatchingErrors];
}

void VEShowWindow(NSWindow *window, NSPoint pixel, VEXConnection *x)
{
  unsigned long shown = VEXWindowOf(window);
  [window orderFrontRegardless];
  XSync([GSCurrentServer() serverDevice], False);
  for (int i = 0; i < 50 && ![x isWindowVisible: shown]; i++)
    [NSThread sleepForTimeInterval: 0.01];
  VEMoveWindow(window, pixel, x);
  /* What was drawn before is lost to a window that was not there yet. */
  [window display];
  XSync([GSCurrentServer() serverDevice], False);
}

void VERoundWindow(NSWindow *window, double radius, VEXConnection *x)
{
  NSSize size = VEPixelSizeOfWindow(window, x);
  int corner = (int)MIN(radius, size.height / 2.0);
  XRectangle rows[2 * corner + 1];
  int count = 0;
  for (int y = 0; y < corner; y++)
    {
      double up = corner - y - 0.5;
      short side = (short)lround(corner - sqrt(corner * corner - up * up));
      unsigned short width = (unsigned short)(size.width - 2 * side);
      rows[count++] = (XRectangle){ side, (short)y, width, 1 };
      rows[count++] =
        (XRectangle){ side, (short)(size.height - 1 - y), width, 1 };
    }
  rows[count++] = (XRectangle){ 0, (short)corner, (unsigned short)size.width,
    (unsigned short)(size.height - 2 * corner) };
  [x beginCatchingErrors];
  XShapeCombineRectangles([x display], VEXWindowOf(window), ShapeBounding, 0,
                          0, rows, count, ShapeSet, Unsorted);
  [x endCatchingErrors];
}

void VEHideWindow(NSWindow *window, VEXConnection *x)
{
  unsigned long hidden = VEXWindowOf(window);
  [window orderOut: nil];
  XSync([GSCurrentServer() serverDevice], False);
  for (int i = 0; i < 100 && [x isWindowVisible: hidden]; i++)
    [NSThread sleepForTimeInterval: 0.01];
}
