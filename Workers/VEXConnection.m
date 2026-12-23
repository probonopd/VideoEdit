/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEXConnection.h"
#import "VEScreenPixels.h"

#include <stdint.h>
#include <unistd.h>
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <X11/extensions/Xrandr.h>

/* The X library has one error handler for the whole process, and the
 * toolkit has its own. */
static int caughtError;
static XErrorHandler previousHandler;

static int CatchError(Display *display, XErrorEvent *event)
{
  (void)display;
  caughtError = event->error_code;
  return 0;
}

NSRect VEEvenFrame(NSRect frame, NSRect screen)
{
  NSRect part = NSIntersectionRect(NSIntegralRect(frame), screen);
  if (NSIsEmptyRect(part))
    return NSZeroRect;
  part.size.width = floor(NSWidth(part) / 2.0) * 2.0;
  part.size.height = floor(NSHeight(part) / 2.0) * 2.0;
  return part;
}

@implementation VEXConnection
{
  Display *_connection;
}

+ (instancetype)connection
{
  Display *display = XOpenDisplay(NULL);
  if (display == NULL)
    return nil;
  VEXConnection *connection = [[[self alloc] init] autorelease];
  connection->_connection = display;
  return connection;
}

- (void)dealloc
{
  if (_connection != NULL)
    XCloseDisplay(_connection);
  [super dealloc];
}

- (void *)display
{
  return _connection;
}

- (unsigned long)root
{
  return DefaultRootWindow(_connection);
}

- (void)beginCatchingErrors
{
  XSync(_connection, False);
  caughtError = 0;
  previousHandler = XSetErrorHandler(CatchError);
}

- (int)endCatchingErrors
{
  XSync(_connection, False);
  XSetErrorHandler(previousHandler);
  return caughtError;
}

- (NSRect)screenFrame
{
  Window root;
  int x, y;
  unsigned int width = 0, height = 0, border, depth;
  /* Asked anew: the size changes when a monitor is plugged in. */
  XGetGeometry(_connection, [self root], &root, &x, &y, &width, &height,
               &border, &depth);
  return NSMakeRect(0, 0, width, height);
}

- (NSArray<NSDictionary *> *)monitors
{
  NSMutableArray *found = [NSMutableArray array];
  int event, error, major = 0, minor = 0, count = 0;
  if (XRRQueryExtension(_connection, &event, &error)
      && XRRQueryVersion(_connection, &major, &minor)
      && (major > 1 || minor >= 5))
    {
      XRRMonitorInfo *monitors =
        XRRGetMonitors(_connection, [self root], True, &count);
      for (int i = 0; i < count; i++)
        {
          char *name = XGetAtomName(_connection, monitors[i].name);
          [found addObject: @{
            @"name": [NSString stringWithUTF8String: name ?: ""] ?: @"",
            @"frame": [NSValue valueWithRect:
              NSMakeRect(monitors[i].x, monitors[i].y,
                         monitors[i].width, monitors[i].height)] }];
          if (name != NULL)
            XFree(name);
        }
      if (monitors != NULL)
        XRRFreeMonitors(monitors);
    }
  if ([found count] == 0)
    [found addObject: @{ @"name": @"",
      @"frame": [NSValue valueWithRect: [self screenFrame]] }];
  return found;
}

- (NSRect)frameOfWindow:(unsigned long)window
{
  XWindowAttributes attributes;
  Window child;
  int x = 0, y = 0;
  BOOL shown = NO;
  [self beginCatchingErrors];
  if (XGetWindowAttributes(_connection, window, &attributes)
      && attributes.map_state == IsViewable)
    shown = XTranslateCoordinates(_connection, window, [self root], 0, 0,
                                  &x, &y, &child);
  if ([self endCatchingErrors] != 0 || !shown)
    return NSZeroRect;
  return NSMakeRect(x, y, attributes.width, attributes.height);
}

- (BOOL)windowExists:(unsigned long)window
{
  XWindowAttributes attributes;
  [self beginCatchingErrors];
  int found = XGetWindowAttributes(_connection, window, &attributes);
  return [self endCatchingErrors] == 0 && found != 0;
}

- (BOOL)isWindowVisible:(unsigned long)window
{
  XWindowAttributes attributes;
  [self beginCatchingErrors];
  Status known = XGetWindowAttributes(_connection, window, &attributes);
  return [self endCatchingErrors] == 0 && known != 0
    && attributes.map_state != IsUnmapped;
}

/* A property as raw bytes, nil when the window does not have it. */
- (NSData *)property:(const char *)name ofWindow:(Window)window
{
  Atom type;
  int format = 0;
  unsigned long count = 0, rest = 0;
  unsigned char *bytes = NULL;
  NSData *data = nil;
  if (XGetWindowProperty(_connection, window,
                         XInternAtom(_connection, name, False), 0, 1024,
                         False, AnyPropertyType, &type, &format, &count,
                         &rest, &bytes) == Success
      && bytes != NULL && count > 0)
    data = [NSData dataWithBytes: bytes
                          length: count * (format == 32 ? sizeof(long)
                                                        : format / 8)];
  if (bytes != NULL)
    XFree(bytes);
  return data;
}

/* A window manager puts the window of the application into one of its own;
 * the application's has the state property. */
- (Window)clientOfWindow:(Window)window depth:(int)depth
{
  if ([self property: "WM_STATE" ofWindow: window] != nil)
    return window;
  if (depth == 0)
    return None;
  Window root, parent, *children = NULL;
  unsigned int count = 0;
  Window client = None;
  if (XQueryTree(_connection, window, &root, &parent, &children, &count))
    for (unsigned int i = 0; i < count && client == None; i++)
      client = [self clientOfWindow: children[i] depth: depth - 1];
  if (children != NULL)
    XFree(children);
  return client;
}

- (NSString *)titleOfWindow:(unsigned long)window
{
  NSString *title = nil;
  [self beginCatchingErrors];
  Window client = [self clientOfWindow: window depth: 3] ?: window;
  for (NSString *name in @[ @"_NET_WM_NAME", @"WM_NAME" ])
    {
      NSData *data = title != nil
        ? nil : [self property: [name UTF8String] ofWindow: client];
      if (data != nil)
        title = [[[NSString alloc] initWithData: data
                                       encoding: NSUTF8StringEncoding]
                  autorelease]
          ?: [[[NSString alloc] initWithData: data
                                    encoding: NSISOLatin1StringEncoding]
               autorelease];
    }
  [self endCatchingErrors];
  return [title length] > 0 ? title : _(@"Window");
}

- (BOOL)isOwnWindow:(Window)window
{
  Window client = [self clientOfWindow: window depth: 3] ?: window;
  NSData *owner = [self property: "_NET_WM_PID" ofWindow: client];
  return [owner length] >= sizeof(long)
    && *(const long *)[owner bytes] == (long)getpid();
}

- (unsigned long)windowAtPoint:(NSPoint)point
{
  Window root, parent, *children = NULL;
  unsigned int count = 0;
  Window found = None;
  [self beginCatchingErrors];
  if (XQueryTree(_connection, [self root], &root, &parent, &children,
                 &count))
    for (unsigned int i = count; i > 0; i--)
      {
        XWindowAttributes a;
        if (!XGetWindowAttributes(_connection, children[i - 1], &a)
            || a.map_state != IsViewable || a.class == InputOnly)
          continue;
        if (!NSPointInRect(point, NSMakeRect(a.x, a.y,
                                             a.width + 2 * a.border_width,
                                             a.height + 2 * a.border_width)))
          continue;
        if ([self isOwnWindow: children[i - 1]])
          continue;
        found = children[i - 1];
        break;
      }
  if (children != NULL)
    XFree(children);
  /* The desktop itself is a window as large as the screen. */
  if (found != None)
    {
      NSData *type = [self property: "_NET_WM_WINDOW_TYPE"
                           ofWindow: [self clientOfWindow: found depth: 3]
                                       ?: found];
      Atom desktop = XInternAtom(_connection, "_NET_WM_WINDOW_TYPE_DESKTOP",
                                 False);
      if ([type length] >= sizeof(long)
          && *(const Atom *)[type bytes] == desktop)
        found = None;
    }
  [self endCatchingErrors];
  return found;
}

/* A menu bar tells the window manager that it is a dock; so do other
 * things at the edges, which are not as low and wide. */
- (NSRect)menuBarIn:(NSRect)monitor
{
  Window root, parent, *children = NULL;
  unsigned int count = 0;
  NSRect found = NSZeroRect;
  [self beginCatchingErrors];
  Atom dock = XInternAtom(_connection, "_NET_WM_WINDOW_TYPE_DOCK", False);
  if (XQueryTree(_connection, [self root], &root, &parent, &children,
                 &count))
    for (unsigned int i = count; i > 0 && NSIsEmptyRect(found); i--)
      {
        XWindowAttributes a;
        if (!XGetWindowAttributes(_connection, children[i - 1], &a)
            || a.map_state != IsViewable || a.class == InputOnly)
          continue;
        NSRect frame = NSMakeRect(a.x, a.y, a.width, a.height);
        if (NSMinY(frame) != NSMinY(monitor)
            || NSMinX(frame) > NSMinX(monitor)
            || NSMaxX(frame) < NSMaxX(monitor)
            || [self isOwnWindow: children[i - 1]])
          continue;
        NSData *type = [self property: "_NET_WM_WINDOW_TYPE"
                             ofWindow: [self clientOfWindow: children[i - 1]
                                                      depth: 3]
                                         ?: children[i - 1]];
        BOOL isDock = [type length] >= sizeof(long)
          && *(const Atom *)[type bytes] == dock;
        /* A film or a slide show over all of the screen. */
        if (!isDock)
          break;
        if (a.height >= 12 && a.height <= 80)
          found = NSIntersectionRect(frame, monitor);
      }
  if (children != NULL)
    XFree(children);
  [self endCatchingErrors];
  return found;
}

- (VEScreenPixels *)pixelsIn:(NSRect)rect
{
  int width = (int)NSWidth(rect), height = (int)NSHeight(rect);
  if (!NSContainsRect([self screenFrame], rect) || width < 1 || height < 1)
    return nil;
  [self beginCatchingErrors];
  XImage *image = XGetImage(_connection, [self root], (int)NSMinX(rect),
                            (int)NSMinY(rect), width, height, AllPlanes,
                            ZPixmap);
  if ([self endCatchingErrors] != 0 || image == NULL)
    {
      if (image != NULL)
        XDestroyImage(image);
      return nil;
    }
  VEScreenPixels *pixels = nil;
  if (image->red_mask == 0xff0000 && image->green_mask == 0xff00
      && image->blue_mask == 0xff)
    {
      NSMutableData *data =
        [NSMutableData dataWithLength: (NSUInteger)width * height * 4];
      uint32_t *into = [data mutableBytes];
      for (int y = 0; y < height; y++)
        for (int x = 0; x < width; x++)
          into[y * width + x] = XGetPixel(image, x, y) & 0xffffff;
      pixels = [[[VEScreenPixels alloc] initWithPixels: data width: width
                                                height: height] autorelease];
    }
  XDestroyImage(image);
  return pixels;
}

- (NSPoint)pointerPosition
{
  Window root, child;
  int x = 0, y = 0, inX, inY;
  unsigned int mask;
  XQueryPointer(_connection, [self root], &root, &child, &x, &y, &inX, &inY,
                &mask);
  return NSMakePoint(x, y);
}

@end
