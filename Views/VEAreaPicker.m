/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAreaPicker.h"
#import "VEViewerFrameView.h"

#include <math.h>

/* Points; less is a click. */
static const CGFloat kSmallest = 8.0;

static VEAreaPicker *current = nil;

@implementation VEAreaPicker
{
  VEViewerFrameView *_viewer;
  NSString *_message;
  void (^_completion)(NSRect area);
  NSPoint _start;
  NSRect _rect;
  BOOL _drawing;
  BOOL _keepsShape;
}

+ (void)pickAreaOf:(VEViewerFrameView *)view
           message:(NSString *)message
        keepsShape:(BOOL)keepsShape
        completion:(void (^)(NSRect area))completion
{
  [self cancel];
  VEAreaPicker *picker = [[self alloc] initWithFrame: [view bounds]];
  picker->_viewer = view;
  picker->_keepsShape = keepsShape;
  picker->_message = [message copy];
  picker->_completion = [completion copy];
  [picker setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [view addSubview: picker];
  [[view window] makeFirstResponder: picker];
  current = picker;
}

+ (void)cancel
{
  VEAreaPicker *picker = current;
  current = nil;
  [picker removeFromSuperview];
  [picker autorelease];
}

- (void)dealloc
{
  [_message release];
  [_completion release];
  [super dealloc];
}

/* The same place as in -[VEViewerFrameView drawRect:]. */
- (NSRect)pictureRect
{
  NSSize size = [[_viewer frameImage] size];
  NSRect bounds = [self bounds];
  if (size.width <= 0.0 || size.height <= 0.0)
    return bounds;
  CGFloat scale = MIN(NSWidth(bounds) / size.width,
                      NSHeight(bounds) / size.height);
  return NSMakeRect((NSWidth(bounds) - size.width * scale) / 2.0,
                    (NSHeight(bounds) - size.height * scale) / 2.0,
                    size.width * scale, size.height * scale);
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  (void)event;
  return YES;
}

/* A rectangle from one corner to the pointer; one of the picture's shape as
 * large as the longer side of the movement asks for. */
- (NSRect)rectTo:(NSPoint)point
{
  if (!_keepsShape)
    return NSMakeRect(MIN(point.x, _start.x), MIN(point.y, _start.y),
                      fabs(point.x - _start.x), fabs(point.y - _start.y));
  NSRect picture = [self pictureRect];
  CGFloat ratio = NSWidth(picture) / NSHeight(picture);
  CGFloat dx = point.x - _start.x, dy = point.y - _start.y;
  CGFloat width = MAX(fabs(dx), fabs(dy) * ratio);
  width = MIN(width, dx < 0.0 ? _start.x - NSMinX(picture)
                              : NSMaxX(picture) - _start.x);
  width = MIN(width, ratio * (dy < 0.0 ? _start.y - NSMinY(picture)
                                       : NSMaxY(picture) - _start.y));
  CGFloat height = width / ratio;
  return NSMakeRect(dx < 0.0 ? _start.x - width : _start.x,
                    dy < 0.0 ? _start.y - height : _start.y, width, height);
}

- (NSPoint)pointOf:(NSEvent *)event
{
  NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
  NSRect picture = [self pictureRect];
  return NSMakePoint(MAX(NSMinX(picture), MIN(NSMaxX(picture), point.x)),
                     MAX(NSMinY(picture), MIN(NSMaxY(picture), point.y)));
}

- (void)mouseDown:(NSEvent *)event
{
  _start = [self pointOf: event];
  _rect = NSZeroRect;
  _drawing = YES;
}

- (void)mouseDragged:(NSEvent *)event
{
  if (!_drawing)
    return;
  _rect = [self rectTo: [self pointOf: event]];
  [_viewer setNeedsDisplay: YES];
}

- (void)mouseUp:(NSEvent *)event
{
  if (!_drawing)
    return;
  _drawing = NO;
  NSRect picture = [self pictureRect];
  NSRect rect = [self rectTo: [self pointOf: event]];
  if (MAX(NSWidth(rect), NSHeight(rect)) < kSmallest)
    {
      CGFloat part = _keepsShape ? 0.5 : 0.25;
      CGFloat width = NSWidth(picture) * part;
      CGFloat height = NSHeight(picture) * part;
      rect = NSMakeRect(
        MAX(NSMinX(picture), MIN(NSMaxX(picture) - width,
                                 _start.x - width / 2.0)),
        MAX(NSMinY(picture), MIN(NSMaxY(picture) - height,
                                 _start.y - height / 2.0)), width, height);
    }
  NSRect area = NSMakeRect(
    (NSMinX(rect) - NSMinX(picture)) / NSWidth(picture),
    (NSMaxY(picture) - NSMaxY(rect)) / NSHeight(picture),
    NSWidth(rect) / NSWidth(picture), NSHeight(rect) / NSHeight(picture));
  void (^completion)(NSRect) = [[_completion retain] autorelease];
  [VEAreaPicker cancel];
  completion(area);
}

- (void)keyDown:(NSEvent *)event
{
  if ([[event charactersIgnoringModifiers] isEqualToString: @"\e"])
    [VEAreaPicker cancel];
  /* Tab would take the keys, and Escape with them, somewhere else. */
  else if ([[event charactersIgnoringModifiers]
             rangeOfCharacterFromSet: [NSCharacterSet
               characterSetWithCharactersInString: @"\t\x19"]].length == 0)
    [super keyDown: event];
}

- (void)cancelOperation:(id)sender
{
  (void)sender;
  [VEAreaPicker cancel];
}

- (void)resetCursorRects
{
  [self addCursorRect: [self pictureRect] cursor: [NSCursor crosshairCursor]];
}

- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  NSRect picture = [self pictureRect];
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: 0.45] set];
  NSRect chosen = NSIsEmptyRect(_rect) ? NSZeroRect : _rect;
  if (NSIsEmptyRect(chosen))
    NSRectFillUsingOperation(picture, NSCompositeSourceOver);
  else
    {
      NSRect parts[4] = {
        NSMakeRect(NSMinX(picture), NSMinY(picture), NSWidth(picture),
                   NSMinY(chosen) - NSMinY(picture)),
        NSMakeRect(NSMinX(picture), NSMaxY(chosen), NSWidth(picture),
                   NSMaxY(picture) - NSMaxY(chosen)),
        NSMakeRect(NSMinX(picture), NSMinY(chosen),
                   NSMinX(chosen) - NSMinX(picture), NSHeight(chosen)),
        NSMakeRect(NSMaxX(chosen), NSMinY(chosen),
                   NSMaxX(picture) - NSMaxX(chosen), NSHeight(chosen))
      };
      for (int i = 0; i < 4; i++)
        NSRectFillUsingOperation(parts[i], NSCompositeSourceOver);
      [[NSColor whiteColor] set];
      NSFrameRectWithWidth(chosen, 1.5);
      return;
    }
  NSDictionary *look = @{
    NSFontAttributeName: [NSFont boldSystemFontOfSize: 13.0],
    NSForegroundColorAttributeName: [NSColor whiteColor] };
  NSSize size = [_message sizeWithAttributes: look];
  [_message drawAtPoint: NSMakePoint(
      NSMidX(picture) - size.width / 2.0, NSMidY(picture) - size.height / 2.0)
         withAttributes: look];
}

@end
