/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETranscriptView.h"

#import "VENumberText.h"
#import "VETranscript.h"
#import "VETranscriptTexts.h"

#include <math.h>

static const CGFloat kMargin = 12.0;
static const CGFloat kFontSize = 13.0;
static const CGFloat kPauseFontSize = 11.0;
static const CGFloat kLineSpace = 5.0;
static const CGFloat kParagraphSpace = 8.0;
/* The words of which the recognizer is less sure are shown lighter. */
static const double kUnsure = 0.5;

/* Where an item stands, in the flipped view. */
typedef struct
{
  CGFloat x;
  CGFloat width;
  NSUInteger line;
} VEItemPlace;

@interface VETranscriptView () <NSTextFieldDelegate>
@end

@implementation VETranscriptView
{
  id<VETranscriptViewDelegate> _delegate;
  VETranscript *_transcript;
  NSRange _selection;
  /* Where the selection was begun, and the end that moves. */
  NSUInteger _anchor;
  NSUInteger _head;
  NSUInteger _currentIndex;
  NSArray<NSValue *> *_matches;
  NSUInteger _currentMatch;
  NSArray<NSArray<NSValue *> *> *_retakes;

  VEItemPlace *_places;
  NSUInteger _count;
  /* The upper edge and the first item of each line; one more at the end. */
  CGFloat *_lineTops;
  NSUInteger *_lineItems;
  NSUInteger _lineCount;
  CGFloat _lineHeight;
  CGFloat _space;
  CGFloat _layoutWidth;
  NSMutableDictionary<NSString *, NSNumber *> *_widths;

  NSTextField *_field;
  NSUInteger _fieldItem;
}

@synthesize delegate = _delegate;
@synthesize transcript = _transcript;
@synthesize selection = _selection;
@synthesize currentIndex = _currentIndex;
@synthesize retakes = _retakes;

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame: frame];
  if (self != nil)
    {
      _currentIndex = NSNotFound;
      _currentMatch = NSNotFound;
      _anchor = _head = NSNotFound;
      _widths = [NSMutableDictionary new];
      NSFont *font = [NSFont systemFontOfSize: kFontSize];
      _lineHeight = ceil([font ascender] - [font descender]) + kLineSpace;
      _space = [self widthOfText: @"n n"] - [self widthOfText: @"nn"];
      [self layOut];
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  [_transcript release];
  [_matches release];
  [_retakes release];
  [_widths release];
  free(_places);
  free(_lineTops);
  free(_lineItems);
  [super dealloc];
}

- (BOOL)isFlipped
{
  return YES;
}

- (BOOL)isOpaque
{
  return YES;
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}

- (BOOL)becomeFirstResponder
{
  [self setNeedsDisplay: YES];
  return YES;
}

- (BOOL)resignFirstResponder
{
  [self setNeedsDisplay: YES];
  return YES;
}

- (void)viewDidMoveToSuperview
{
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center removeObserver: self];
  NSClipView *clip = (NSClipView *)[self superview];
  if (![clip isKindOfClass: [NSClipView class]])
    return;
  [clip setPostsBoundsChangedNotifications: YES];
  [clip setPostsFrameChangedNotifications: YES];
  [center addObserver: self selector: @selector(didScroll:)
                 name: NSViewBoundsDidChangeNotification object: clip];
  [center addObserver: self selector: @selector(clipViewDidResize:)
                 name: NSViewFrameDidChangeNotification object: clip];
  [self fitWidth];
}

- (void)clipViewDidResize:(NSNotification *)notification
{
  (void)notification;
  [self fitWidth];
}

- (void)didScroll:(NSNotification *)notification
{
  (void)notification;
  [self renewToolTips];
}

#pragma mark - Layout

- (NSDictionary *)attributesOfItem:(VETranscriptItem *)item
{
  static NSDictionary *sure = nil, *unsure = nil, *pause = nil,
    *removed = nil;
  if (sure == nil)
    {
      NSFont *font = [NSFont systemFontOfSize: kFontSize];
      sure = [@{ NSFontAttributeName: font,
                 NSForegroundColorAttributeName:
                   [NSColor colorWithCalibratedWhite: 0.05 alpha: 1.0] }
               retain];
      unsure = [@{ NSFontAttributeName: font,
                   NSForegroundColorAttributeName:
                     [NSColor colorWithCalibratedWhite: 0.52 alpha: 1.0] }
                 retain];
      removed = [@{ NSFontAttributeName: font,
                    NSForegroundColorAttributeName:
                      [NSColor colorWithCalibratedWhite: 0.62 alpha: 1.0] }
                  retain];
      pause = [@{ NSFontAttributeName: [NSFont systemFontOfSize:
                                                 kPauseFontSize],
                  NSForegroundColorAttributeName:
                    [NSColor colorWithCalibratedRed: 0.25 green: 0.42
                                               blue: 0.62 alpha: 1.0] }
                retain];
    }
  if (item.isPause)
    return pause;
  if (item.isRemoved)
    return removed;
  return item.confidence < kUnsure ? unsure : sure;
}

- (CGFloat)widthOfText:(NSString *)text
{
  NSNumber *width = _widths[text];
  if (width == nil)
    {
      width = @(ceil([text sizeWithAttributes: @{ NSFontAttributeName:
                [NSFont systemFontOfSize: kFontSize] }].width));
      _widths[text] = width;
    }
  return [width doubleValue];
}

+ (NSString *)textOfPause:(VETranscriptItem *)pause
{
  if (pause.isUnknown)
    return @"[...]";
  return pause.duration < 60.0
    ? [VENumberText stringWithFormat: TL(@"[%.1f s]"), pause.duration]
    : [NSString stringWithFormat: TL(@"[%d:%02d min]"),
         (int)pause.duration / 60, (int)pause.duration % 60];
}

- (NSString *)textOfItem:(VETranscriptItem *)item
{
  return item.isPause ? [VETranscriptView textOfPause: item] : item.text;
}

- (void)beginLineAt:(CGFloat)top item:(NSUInteger)index
{
  _lineTops[_lineCount] = top;
  _lineItems[_lineCount] = index;
  _lineCount++;
}

/* Every line begins with an item, so there are never more of them. */
- (void)layOut
{
  NSArray<VETranscriptItem *> *items = _transcript.items;
  _count = [items count];
  _layoutWidth = NSWidth([self frame]);
  _places = realloc(_places, (_count + 1) * sizeof(VEItemPlace));
  _lineTops = realloc(_lineTops, (_count + 2) * sizeof(CGFloat));
  _lineItems = realloc(_lineItems, (_count + 2) * sizeof(NSUInteger));
  _lineCount = 0;
  CGFloat right = _layoutWidth - kMargin;
  CGFloat x = kMargin, top = kMargin;
  for (NSUInteger i = 0; i < _count; i++)
    {
      VETranscriptItem *item = items[i];
      /* A pause is written smaller; its width is not worth keeping. */
      CGFloat width = item.isPause
        ? ceil([[self textOfItem: item] sizeWithAttributes:
            [self attributesOfItem: item]].width)
        : [self widthOfText: item.text];
      BOOL paragraph = [_transcript paragraphBeginsAtIndex: i];
      if (i == 0)
        [self beginLineAt: top item: 0];
      else if (paragraph || x + width > right)
        {
          top += _lineHeight + (paragraph ? kParagraphSpace : 0.0);
          x = kMargin;
          [self beginLineAt: top item: i];
        }
      _places[i].x = x;
      _places[i].width = MIN(width, MAX(20.0, right - kMargin));
      _places[i].line = _lineCount - 1;
      x += width + _space;
    }
  CGFloat height = _count > 0 ? top + _lineHeight + kMargin : 0.0;
  _lineTops[_lineCount] = height;
  _lineItems[_lineCount] = _count;
  NSRect seen = [[self superview] bounds];
  NSSize size = NSMakeSize(_layoutWidth, MAX(height, NSHeight(seen)));
  if (!NSEqualSizes(size, [self frame].size))
    [self setFrameSize: size];
}

- (void)fitWidth
{
  NSRect seen = [[self superview] bounds];
  if (NSWidth(seen) <= 0.0)
    return;
  if (NSWidth(seen) == _layoutWidth
      && NSHeight([self frame]) == MAX(_lineTops[_lineCount], NSHeight(seen)))
    return;
  /* What stood at the top stays there. */
  NSUInteger first = [self firstVisibleItem];
  [self setFrameSize: NSMakeSize(NSWidth(seen), NSHeight([self frame]))];
  [self layOut];
  [self scrollItemToTop: first];
  [self renewToolTips];
  [self setNeedsDisplay: YES];
}

/* The last line that begins above y. */
- (NSUInteger)lineAtHeight:(CGFloat)y
{
  NSUInteger low = 0, high = _lineCount;
  while (low < high)
    {
      NSUInteger middle = (low + high) / 2;
      if (_lineTops[middle] <= y)
        low = middle + 1;
      else
        high = middle;
    }
  return low > 0 ? low - 1 : 0;
}

- (NSUInteger)firstVisibleItem
{
  if (_lineCount == 0)
    return NSNotFound;
  return _lineItems[[self lineAtHeight: NSMinY([self visibleRect]) + 1.0]];
}

- (void)scrollItemToTop:(NSUInteger)index
{
  if (index == NSNotFound || index >= _count || _places[index].line == 0)
    return;
  [self scrollPoint: NSMakePoint(0.0,
    _lineTops[_places[index].line] - kMargin / 2.0)];
}

- (NSRect)rectOfItem:(NSUInteger)index
{
  if (index >= _count)
    return NSZeroRect;
  return NSMakeRect(_places[index].x, _lineTops[_places[index].line],
                    _places[index].width, _lineHeight);
}

- (NSUInteger)itemAtPoint:(NSPoint)point
{
  if (_lineCount == 0)
    return NSNotFound;
  NSUInteger line = [self lineAtHeight: point.y];
  if (point.y < _lineTops[0] || point.y > _lineTops[line] + _lineHeight)
    return NSNotFound;
  for (NSUInteger i = _lineItems[line]; i < _lineItems[line + 1]; i++)
    if (point.x >= _places[i].x - _space / 2.0
        && point.x < _places[i].x + _places[i].width + _space / 2.0)
      return i;
  return NSNotFound;
}

/* For a drag, which goes on beside the text as well. */
- (NSUInteger)itemNearestPoint:(NSPoint)point
{
  if (_lineCount == 0)
    return NSNotFound;
  if (point.y < _lineTops[0])
    return 0;
  NSUInteger line = [self lineAtHeight: point.y];
  NSUInteger last = _lineItems[line + 1] - 1;
  for (NSUInteger i = _lineItems[line]; i < last; i++)
    if (point.x < _places[i].x + _places[i].width + _space / 2.0)
      return i;
  return last;
}

- (void)redrawItems:(NSRange)range
{
  if (range.length == 0 || range.location >= _count)
    return;
  NSUInteger last = MIN(NSMaxRange(range), _count) - 1;
  CGFloat top = _lineTops[_places[range.location].line];
  CGFloat bottom = _lineTops[_places[last].line] + _lineHeight;
  [self setNeedsDisplayInRect:
    NSMakeRect(0.0, top - 2.0, NSWidth([self bounds]), bottom - top + 4.0)];
}

#pragma mark - What is shown

- (BOOL)selectionStaysIn:(VETranscript *)transcript
{
  if (_selection.length == 0
      || NSMaxRange(_selection) > [transcript.items count])
    return NO;
  for (NSUInteger i = _selection.location; i < NSMaxRange(_selection); i++)
    {
      VETranscriptItem *before = _transcript.items[i];
      VETranscriptItem *now = transcript.items[i];
      if (before.isPause != now.isPause
          || !(before.key == now.key || [before.key isEqualToString: now.key])
          || fabs(before.start - now.start) > 0.001)
        return NO;
    }
  return YES;
}

/* The same word, or the one at its place when it was recognized anew. */
- (NSUInteger)placeOfItem:(VETranscriptItem *)item in:(VETranscript *)transcript
{
  NSUInteger found = NSNotFound;
  double least = 0.5;
  for (NSUInteger i = 0; i < [transcript.items count]; i++)
    {
      VETranscriptItem *other = transcript.items[i];
      if (other.isPause || ![other.assetID isEqualToString: item.assetID]
          || ![other.clipID isEqualToString: item.clipID])
        continue;
      double apart = fabs(other.sourceStart - item.sourceStart);
      if (apart < least)
        {
          least = apart;
          found = i;
        }
    }
  return found;
}

- (void)setTranscript:(VETranscript *)transcript
{
  if (transcript == _transcript)
    return;
  NSUInteger corrected = _field == nil ? NSNotFound
    : [self placeOfItem: _transcript.items[_fieldItem] in: transcript];
  if (corrected == NSNotFound)
    [self endCorrection];
  BOOL stays = [self selectionStaysIn: transcript];
  ASSIGN(_transcript, transcript);
  DESTROY(_matches);
  DESTROY(_retakes);
  _currentMatch = NSNotFound;
  _currentIndex = NSNotFound;
  [self layOut];
  if (_field != nil)
    {
      /* What is being typed goes on where the word is now. */
      _fieldItem = corrected;
      [_field setFrame: [self frameOfCorrection]];
      [self selectFrom: corrected to: corrected];
    }
  else if (!stays)
    self.selection = NSMakeRange(0, 0);
  [self renewToolTips];
  [self setNeedsDisplay: YES];
}

- (void)setSelection:(NSRange)selection
{
  if (NSMaxRange(selection) > _count || selection.length == 0)
    selection = NSMakeRange(0, 0);
  if (selection.length == 0)
    _anchor = _head = NSNotFound;
  else if (_anchor == NSNotFound || !NSLocationInRange(_anchor, selection)
           || !NSLocationInRange(_head, selection))
    {
      _anchor = selection.location;
      _head = NSMaxRange(selection) - 1;
    }
  if (NSEqualRanges(selection, _selection))
    return;
  [self redrawItems: _selection];
  _selection = selection;
  [self redrawItems: _selection];
  [_delegate transcriptViewDidChangeSelection: self];
}

- (void)setCurrentIndex:(NSUInteger)index
{
  if (index == _currentIndex)
    return;
  [self redrawItems: NSMakeRange(_currentIndex, 1)];
  _currentIndex = index;
  [self redrawItems: NSMakeRange(_currentIndex, 1)];
}

- (void)setMatches:(NSArray<NSValue *> *)matches current:(NSUInteger)current
{
  ASSIGNCOPY(_matches, matches);
  _currentMatch = current;
  [self setNeedsDisplay: YES];
}

- (void)setRetakes:(NSArray<NSArray<NSValue *> *> *)retakes
{
  ASSIGNCOPY(_retakes, retakes);
  [self renewToolTips];
  [self setNeedsDisplay: YES];
}

- (NSArray<NSValue *> *)retakeOfItem:(NSUInteger)index
{
  for (NSArray<NSValue *> *group in _retakes)
    for (NSValue *sentence in group)
      if (NSLocationInRange(index, [sentence rangeValue]))
        return group;
  return nil;
}

- (void)revealItem:(NSUInteger)index
{
  if (index >= _count)
    return;
  NSRect rect = [self rectOfItem: index];
  NSRect seen = [self visibleRect];
  if (NSMinY(rect) >= NSMinY(seen) && NSMaxY(rect) <= NSMaxY(seen))
    return;
  /* A third from the top, so that what comes next is seen as well. */
  CGFloat top = MIN(NSMinY(rect) - floor(NSHeight(seen) / 3.0),
                    NSHeight([self frame]) - NSHeight(seen));
  [self scrollPoint: NSMakePoint(0.0, MAX(0.0, top))];
}

#pragma mark - Drawing

- (void)fillItems:(NSRange)range from:(NSUInteger)first to:(NSUInteger)end
            color:(NSColor *)color
{
  NSUInteger i = MAX(range.location, first);
  NSUInteger stop = MIN(NSMaxRange(range), end);
  [color setFill];
  while (i < stop)
    {
      NSUInteger last = MIN(stop, _lineItems[_places[i].line + 1]) - 1;
      NSRect rect = NSUnionRect([self rectOfItem: i], [self rectOfItem: last]);
      [[NSBezierPath bezierPathWithRoundedRect:
        NSInsetRect(rect, -2.0, 1.0) xRadius: 3.0 yRadius: 3.0] fill];
      i = last + 1;
    }
}

- (void)drawRetakesFrom:(NSUInteger)first to:(NSUInteger)end
{
  NSColor *tint = [NSColor colorWithCalibratedRed: 1.0 green: 0.92 blue: 0.78
                                            alpha: 1.0];
  NSColor *bar = [NSColor colorWithCalibratedRed: 0.93 green: 0.60 blue: 0.15
                                           alpha: 1.0];
  for (NSArray<NSValue *> *group in _retakes)
    for (NSValue *value in group)
      {
        NSRange sentence = NSIntersectionRange([value rangeValue],
                                               NSMakeRange(first, end - first));
        if (sentence.length == 0)
          continue;
        [self fillItems: sentence from: first to: end color: tint];
        [bar setFill];
        CGFloat top = _lineTops[_places[sentence.location].line];
        CGFloat bottom =
          _lineTops[_places[NSMaxRange(sentence) - 1].line] + _lineHeight;
        NSRectFill(NSMakeRect(3.0, top + 2.0, 3.0, bottom - top - 4.0));
      }
}

- (void)drawRect:(NSRect)dirtyRect
{
  [[NSColor whiteColor] setFill];
  NSRectFill(dirtyRect);
  if (_lineCount == 0)
    return;
  NSUInteger first = _lineItems[[self lineAtHeight: NSMinY(dirtyRect)]];
  NSUInteger end = _lineItems[[self lineAtHeight: NSMaxY(dirtyRect)] + 1];

  [self drawRetakesFrom: first to: end];
  NSColor *match = [NSColor colorWithCalibratedRed: 1.0 green: 0.95 blue: 0.45
                                             alpha: 1.0];
  NSColor *meant = [NSColor colorWithCalibratedRed: 1.0 green: 0.78 blue: 0.2
                                             alpha: 1.0];
  for (NSUInteger i = 0; i < [_matches count]; i++)
    [self fillItems: [_matches[i] rangeValue] from: first to: end
              color: i == _currentMatch ? meant : match];
  BOOL key = [[self window] firstResponder] == self;
  [self fillItems: _selection from: first to: end
            color: key ? [NSColor colorWithCalibratedRed: 0.70 green: 0.83
                                                    blue: 1.0 alpha: 1.0]
                       : [NSColor colorWithCalibratedWhite: 0.84 alpha: 1.0]];

  NSArray<VETranscriptItem *> *items = _transcript.items;
  NSFont *font = [NSFont systemFontOfSize: kFontSize];
  NSFont *small = [NSFont systemFontOfSize: kPauseFontSize];
  CGFloat down = floor([font ascender] - [small ascender]);
  for (NSUInteger i = first; i < end; i++)
    {
      VETranscriptItem *item = items[i];
      NSRect rect = [self rectOfItem: i];
      if (i == _currentIndex)
        {
          /* A line, which is seen on every background. */
          [[NSColor colorWithCalibratedRed: 0.16 green: 0.42 blue: 0.85
                                     alpha: 1.0] setFill];
          NSRectFill(NSMakeRect(NSMinX(rect), NSMaxY(rect) - 3.0,
                                NSWidth(rect), 2.0));
        }
      [[self textOfItem: item]
        drawInRect: NSMakeRect(NSMinX(rect), NSMinY(rect) + 2.0
                                 + (item.isPause ? down : 0.0),
                               NSWidth(rect) + _space, _lineHeight)
        withAttributes: [self attributesOfItem: item]];
      if (item.isRemoved)
        {
          /* The toolkit does not draw text that is struck through. */
          [[NSColor colorWithCalibratedWhite: 0.45 alpha: 1.0] setFill];
          NSRectFill(NSMakeRect(NSMinX(rect),
            floor(NSMinY(rect) + 2.0 + [font ascender] * 0.68),
            NSWidth(rect), 1.0));
        }
    }
}

#pragma mark - Tooltips

- (void)renewToolTips
{
  [self removeAllToolTips];
  NSRect seen = [self visibleRect];
  if (_lineCount == 0 || NSIsEmptyRect(seen))
    return;
  NSUInteger end = _lineItems[[self lineAtHeight: NSMaxY(seen)] + 1];
  for (NSUInteger i = [self firstVisibleItem]; i < end; i++)
    if ([self toolTipOfItem: i] != nil)
      [self addToolTipRect: [self rectOfItem: i] owner: self userData: NULL];
}

- (NSString *)toolTipOfItem:(NSUInteger)index
{
  if (index >= _count)
    return nil;
  VETranscriptItem *item = _transcript.items[index];
  if (item.isUnknown)
    return TL(@"The sound here was not recognized, or not yet, so words are "
              @"missing. Such a part is never cut as a pause.");
  if (item.isPause)
    return TL(@"A pause: nobody speaks here. Click it and press Delete to take "
              @"it out of the film.");
  if (item.isRemoved)
    return TL(@"This word was taken out of the text. To bring it back, "
              @"double-click it and press Return.");
  if (item.confidence < kUnsure)
    return TL(@"The recognition is not sure about this word. Double-click it "
              @"to write the right one.");
  if ([self retakeOfItem: index] != nil)
    return TL(@"Retake: this sentence seems to be said several times. "
              @"Right-click the best one to keep only that.");
  return nil;
}

- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag
             point:(NSPoint)point userData:(void *)data
{
  (void)view;
  (void)tag;
  (void)data;
  return [self toolTipOfItem: [self itemAtPoint: point]];
}

#pragma mark - Mouse

- (void)selectFrom:(NSUInteger)anchor to:(NSUInteger)head
{
  _anchor = anchor;
  _head = head;
  NSUInteger first = MIN(anchor, head);
  self.selection = NSMakeRange(first, MAX(anchor, head) - first + 1);
}

- (void)mouseDown:(NSEvent *)event
{
  /* A word that is being corrected is taken over first. */
  [self takeOverCorrection];
  [[self window] makeFirstResponder: self];
  NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
  NSUInteger index = [self itemAtPoint: point];
  if (index == NSNotFound)
    {
      self.selection = NSMakeRange(0, 0);
      return;
    }
  if ([event clickCount] == 2 && ![_transcript.items[index] isPause])
    {
      [self correctItem: index];
      return;
    }
  if (([event modifierFlags] & NSShiftKeyMask) != 0 && _anchor != NSNotFound)
    {
      [self selectFrom: _anchor to: index];
      return;
    }
  [self selectFrom: index to: index];
  [_delegate transcriptView: self didGoToItem: _transcript.items[index]];
}

- (void)mouseDragged:(NSEvent *)event
{
  if (_anchor == NSNotFound || _field != nil)
    return;
  [self autoscroll: event];
  NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
  NSUInteger index = [self itemNearestPoint: point];
  if (index != NSNotFound)
    [self selectFrom: _anchor to: index];
}

- (NSMenu *)menuForEvent:(NSEvent *)event
{
  [[self window] makeFirstResponder: self];
  NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
  NSUInteger index = [self itemAtPoint: point];
  if (index != NSNotFound && !NSLocationInRange(index, _selection))
    [self selectFrom: index to: index];
  return [_delegate menuForTranscriptView: self];
}

#pragma mark - Keyboard

- (void)moveTo:(NSUInteger)index extending:(BOOL)extend
{
  if (extend && _anchor != NSNotFound)
    [self selectFrom: _anchor to: index];
  else
    {
      [self selectFrom: index to: index];
      [_delegate transcriptView: self didGoToItem: _transcript.items[index]];
    }
  [self revealItem: index];
}

/* The item above or below, about as far to the right. */
- (NSUInteger)itemFrom:(NSUInteger)index lines:(NSInteger)lines
{
  NSInteger line = (NSInteger)_places[index].line + lines;
  if (line < 0 || line >= (NSInteger)_lineCount)
    return index;
  return [self itemNearestPoint: NSMakePoint(NSMidX([self rectOfItem: index]),
                                             _lineTops[line] + 1.0)];
}

- (void)keyDown:(NSEvent *)event
{
  NSString *characters = [event charactersIgnoringModifiers];
  unichar key = [characters length] > 0 ? [characters characterAtIndex: 0] : 0;
  BOOL extend = ([event modifierFlags] & NSShiftKeyMask) != 0;
  if (key == ' ')
    {
      [_delegate transcriptViewDidRequestTogglePlayback: self];
      return;
    }
  if (_count == 0)
    {
      [super keyDown: event];
      return;
    }
  /* Without a selection the keys begin at what is said now. */
  BOOL begun = _head != NSNotFound;
  NSUInteger from = begun ? _head
    : _currentIndex != NSNotFound ? _currentIndex : 0;
  switch (key)
    {
    case NSLeftArrowFunctionKey:
      [self moveTo: begun && from > 0 ? from - 1 : from extending: extend];
      return;
    case NSRightArrowFunctionKey:
      [self moveTo: begun ? MIN(from + 1, _count - 1) : from
         extending: extend];
      return;
    case NSUpArrowFunctionKey:
      [self moveTo: [self itemFrom: from lines: -1] extending: extend];
      return;
    case NSDownArrowFunctionKey:
      [self moveTo: [self itemFrom: from lines: 1] extending: extend];
      return;
    case NSHomeFunctionKey:
      [self moveTo: 0 extending: extend];
      return;
    case NSEndFunctionKey:
      [self moveTo: _count - 1 extending: extend];
      return;
    case NSDeleteCharacter:
    case NSBackspaceCharacter:
    case NSDeleteFunctionKey:
      if (_selection.length > 0)
        [_delegate transcriptViewDidRequestDelete: self];
      return;
    case NSCarriageReturnCharacter:
    case NSEnterCharacter:
      if (_selection.length == 1)
        [self correctItem: _selection.location];
      return;
    case 0x1b:
      self.selection = NSMakeRange(0, 0);
      return;
    default:
      [super keyDown: event];
    }
}

#pragma mark - Correcting a word

- (NSTextField *)correctionField
{
  return _field;
}

- (NSRect)frameOfCorrection
{
  NSRect rect = NSInsetRect([self rectOfItem: _fieldItem], -4.0, -1.0);
  rect.size.width = MAX(NSWidth(rect) + 40.0, 110.0);
  if (NSMaxX(rect) > NSWidth([self bounds]) - 2.0)
    rect.origin.x = MAX(2.0, NSWidth([self bounds]) - 2.0 - NSWidth(rect));
  return NSIntegralRect(rect);
}

- (void)correctItem:(NSUInteger)index
{
  if (index >= _count || [_transcript.items[index] isPause])
    return;
  [self endCorrection];
  [self selectFrom: index to: index];
  [self revealItem: index];
  _fieldItem = index;
  _field = [[NSTextField alloc] initWithFrame: [self frameOfCorrection]];
  [_field setFont: [NSFont systemFontOfSize: kFontSize]];
  [_field setStringValue: [_transcript.items[index] text]];
  [_field setToolTip: TL(@"The word as it is meant. Return takes it over, "
                         @"Escape leaves it. Only the text changes, not the "
                         @"film.")];
  [_field setDelegate: self];
  [self addSubview: _field];
  [_field release];
  [[self window] makeFirstResponder: _field];
  [_field selectText: nil];
}

- (void)endCorrection
{
  if (_field == nil)
    return;
  NSTextField *field = [[_field retain] autorelease];
  _field = nil;
  [field setDelegate: nil];
  if ([field currentEditor] != nil)
    [[self window] makeFirstResponder: self];
  [self setNeedsDisplayInRect: NSInsetRect([field frame], -3.0, -3.0)];
  [field removeFromSuperview];
}

- (void)takeOverCorrection
{
  [self takeOverCorrectionByReturn: NO];
}

- (void)returnWasPressed
{
  [self takeOverCorrectionByReturn: YES];
}

- (void)takeOverCorrectionByReturn:(BOOL)isReturn
{
  if (_field == nil)
    return;
  /* What is typed is in the editor until the field ends. */
  NSText *editor = [_field currentEditor];
  NSString *text = editor != nil ? [[[editor string] copy] autorelease]
                                 : [_field stringValue];
  text = [text stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  VETranscriptItem *item =
    [[_transcript.items[_fieldItem] retain] autorelease];
  [self endCorrection];
  /* Return brings a word back as it was; going elsewhere does not. */
  if (![text isEqualToString: item.text] || (item.isRemoved && isReturn))
    [_delegate transcriptView: self didCorrectItem: item to: text];
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)editor
  doCommandBySelector:(SEL)command
{
  (void)control;
  (void)editor;
  if (sel_isEqual(command, @selector(insertNewline:)))
    {
      [self performSelector: @selector(returnWasPressed) withObject: nil
                 afterDelay: 0.0];
      return YES;
    }
  if (!sel_isEqual(command, @selector(cancelOperation:))
      && !sel_isEqual(command, @selector(cancel:)))
    return NO;
  /* Deferred: the editor is still busy with the key. */
  [self performSelector: @selector(endCorrection) withObject: nil
             afterDelay: 0.0];
  return YES;
}

/* The user went on to something else. */
- (void)controlTextDidEndEditing:(NSNotification *)notification
{
  if ([notification object] == _field)
    [self performSelector: @selector(takeOverCorrection) withObject: nil
               afterDelay: 0.0];
}

#pragma mark - Menu actions

- (void)selectAll:(id)sender
{
  (void)sender;
  if (_count > 0)
    [self selectFrom: 0 to: _count - 1];
}

- (void)deselectAll:(id)sender
{
  (void)sender;
  self.selection = NSMakeRange(0, 0);
}

- (void)copy:(id)sender
{
  (void)sender;
  if (_selection.length == 0)
    return;
  NSPasteboard *board = [NSPasteboard generalPasteboard];
  [board declareTypes: @[ NSStringPboardType ] owner: nil];
  [board setString: [_transcript textOfItems: _selection]
           forType: NSStringPboardType];
}

/* Whoever works in the text means the words, not the clip that is selected
 * in the timeline. */
- (void)deleteSelected:(id)sender
{
  (void)sender;
  if (_selection.length > 0)
    [_delegate transcriptViewDidRequestDelete: self];
}

- (void)delete:(id)sender
{
  [self deleteSelected: sender];
}

- (void)rippleDeleteSelected:(id)sender
{
  [self deleteSelected: sender];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  BOOL possible = sel_isEqual([item action], @selector(selectAll:))
    ? _count > 0 : _selection.length > 0;
  [item setToolTip: possible ? nil
    : TL(@"Select words in the transcript first.")];
  return possible;
}

@end
