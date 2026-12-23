/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEScreenChooser.h"
#import "VEXConnection.h"

#include <poll.h>
#include <X11/Xlib.h>
#include <X11/cursorfont.h>
#include <X11/keysym.h>

static const int kThickness = 3;
/* Red, as the sign of recording. */
static const unsigned long kColor = 0xE0352B;

/* A smaller area was a click, not a rectangle. */
static const double kSmallestArea = 16.0;

@implementation VEScreenOutline
{
  VEXConnection *_connection;
  Window _sides[4];
  NSRect _frame;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _connection = [[VEXConnection connection] retain];
      if (_connection == nil)
        {
          [self release];
          return nil;
        }
      Display *display = [_connection display];
      XColor color = { 0 };
      color.red = ((kColor >> 16) & 255) * 257;
      color.green = ((kColor >> 8) & 255) * 257;
      color.blue = (kColor & 255) * 257;
      XAllocColor(display, DefaultColormap(display, DefaultScreen(display)),
                  &color);
      XSetWindowAttributes attributes = { 0 };
      attributes.background_pixel = color.pixel;
      /* No window manager may move or frame them. */
      attributes.override_redirect = True;
      for (int i = 0; i < 4; i++)
        _sides[i] = XCreateWindow(display, [_connection root], -10, -10, 1, 1,
                                  0, CopyFromParent, InputOutput,
                                  CopyFromParent,
                                  CWBackPixel | CWOverrideRedirect,
                                  &attributes);
    }
  return self;
}

- (void)dealloc
{
  /* The windows go with their connection. */
  [_connection release];
  [super dealloc];
}

- (void)showAround:(NSRect)frame
{
  if (NSEqualRects(frame, _frame))
    return;
  if (NSIsEmptyRect(frame))
    {
      [self hide];
      return;
    }
  _frame = frame;
  Display *display = [_connection display];
  int x = NSMinX(frame), y = NSMinY(frame);
  int width = NSWidth(frame), height = NSHeight(frame);
  int t = kThickness;
  const int places[4][4] = {
    { x - t, y - t, width + 2 * t, t },
    { x - t, y + height, width + 2 * t, t },
    { x - t, y, t, height },
    { x + width, y, t, height }
  };
  for (int i = 0; i < 4; i++)
    {
      XMoveResizeWindow(display, _sides[i], places[i][0], places[i][1],
                        places[i][2], places[i][3]);
      XMapRaised(display, _sides[i]);
    }
  XSync(display, True);
}

- (void)hide
{
  _frame = NSZeroRect;
  for (int i = 0; i < 4; i++)
    XUnmapWindow([_connection display], _sides[i]);
  XSync([_connection display], True);
}

@end

@implementation VEScreenChooser

static NSRect Between(NSPoint a, NSPoint b)
{
  return NSMakeRect(MIN(a.x, b.x), MIN(a.y, b.y), fabs(a.x - b.x) + 1.0,
                    fabs(a.y - b.y) + 1.0);
}

/* Takes the mouse and the keyboard away from everything else; something
 * else may hold them for a moment, such as the menu this was chosen in. */
+ (BOOL)grabOn:(VEXConnection *)x cursor:(Cursor)cursor
{
  Display *display = [x display];
  for (int attempt = 0; attempt < 40; attempt++)
    {
      int mouse = XGrabPointer(display, [x root], False,
                               ButtonPressMask | ButtonReleaseMask
                                 | PointerMotionMask,
                               GrabModeAsync, GrabModeAsync, None, cursor,
                               CurrentTime);
      int keyboard = mouse != GrabSuccess ? mouse
        : XGrabKeyboard(display, [x root], False, GrabModeAsync,
                        GrabModeAsync, CurrentTime);
      if (keyboard == GrabSuccess)
        return YES;
      if (mouse == GrabSuccess)
        XUngrabPointer(display, CurrentTime);
      [NSThread sleepForTimeInterval: 0.05];
    }
  return NO;
}

/* Waits for the next event and lets the application draw meanwhile. */
+ (void)nextEvent:(XEvent *)event display:(Display *)display
{
  while (XPending(display) == 0)
    {
      struct pollfd waiting = { ConnectionNumber(display), POLLIN, 0 };
      if (poll(&waiting, 1, 40) == 0)
        [[NSRunLoop currentRunLoop]
          runMode: NSDefaultRunLoopMode
       beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.001]];
    }
  XNextEvent(display, event);
}

+ (VECaptureSource *)chooseWindow:(BOOL)wantsWindow
{
  VEXConnection *x = [VEXConnection connection];
  VEScreenOutline *outline = [[[VEScreenOutline alloc] init] autorelease];
  if (x == nil || outline == nil)
    return nil;
  Display *display = [x display];
  Cursor cursor = XCreateFontCursor(display, XC_crosshair);
  if (![self grabOn: x cursor: cursor])
    return nil;

  NSRect screen = [x screenFrame];
  VECaptureSource *chosen = nil;
  NSPoint start = NSZeroPoint;
  BOOL drawing = NO, done = NO;
  if (wantsWindow)
    [outline showAround:
      [x frameOfWindow: [x windowAtPoint: [x pointerPosition]]]];
  while (!done)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      XEvent event;
      [self nextEvent: &event display: display];
      /* Of many moves only the last one matters. */
      while (event.type == MotionNotify
             && XCheckTypedEvent(display, MotionNotify, &event))
        ;
      if (event.type == KeyPress)
        done = XLookupKeysym(&event.xkey, 0) == XK_Escape;
      else if (event.type == ButtonPress && event.xbutton.button != 1)
        done = event.xbutton.button <= 3;
      else if (event.type == MotionNotify && wantsWindow)
        [outline showAround: [x frameOfWindow: [x windowAtPoint:
          NSMakePoint(event.xmotion.x_root, event.xmotion.y_root)]]];
      else if (event.type == MotionNotify && drawing)
        [outline showAround:
          Between(start, NSMakePoint(event.xmotion.x_root,
                                     event.xmotion.y_root))];
      else if (event.type == ButtonPress && !wantsWindow)
        {
          start = NSMakePoint(event.xbutton.x_root, event.xbutton.y_root);
          drawing = YES;
        }
      else if (event.type == ButtonRelease && event.xbutton.button == 1)
        {
          NSPoint point = NSMakePoint(event.xbutton.x_root,
                                      event.xbutton.y_root);
          if (wantsWindow)
            {
              unsigned long window = [x windowAtPoint: point];
              NSRect frame = VEEvenFrame([x frameOfWindow: window], screen);
              if (window != 0 && !NSIsEmptyRect(frame))
                {
                  chosen = [[VECaptureSource
                    sourceWithKind: VECaptureKindWindow frame: frame
                              name: [x titleOfWindow: window]] retain];
                  chosen.window = window;
                  done = YES;
                }
            }
          else if (drawing)
            {
              NSRect frame = VEEvenFrame(Between(start, point), screen);
              drawing = NO;
              [outline hide];
              if (NSWidth(frame) >= kSmallestArea
                  && NSHeight(frame) >= kSmallestArea)
                {
                  chosen = [[VECaptureSource
                    sourceWithKind: VECaptureKindArea frame: frame
                              name: _(@"Area")] retain];
                  done = YES;
                }
            }
        }
      [pool release];
    }
  XUngrabKeyboard(display, CurrentTime);
  XUngrabPointer(display, CurrentTime);
  XFreeCursor(display, cursor);
  XSync(display, False);
  [outline hide];
  return [chosen autorelease];
}

+ (VECaptureSource *)chooseWindow
{
  return [self chooseWindow: YES];
}

+ (VECaptureSource *)chooseArea
{
  return [self chooseWindow: NO];
}

@end
