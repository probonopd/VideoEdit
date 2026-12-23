/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelineView+Words.h"

#import "VEClip.h"
#import "VEFilmSpeech.h"
#import "VEPreferences.h"
#import "VETimelineLayout.h"
#import "VETranscript.h"

/* Nobody speaks much faster than three words in a second; below this they
 * would lie on top of each other. */
static const double kLeastZoom = 90.0;
/* The waveform and the name need room as well. */
static const CGFloat kLeastHeight = 40.0;
static const CGFloat kSpace = 4.0;

@implementation VETimelineView (Words)

- (NSDictionary *)wordAttributes
{
  CGFloat size = [[VEPreferences sharedPreferences] timelineTextSize];
  return @{ NSFontAttributeName: [NSFont systemFontOfSize: size],
            NSForegroundColorAttributeName: [NSColor whiteColor] };
}

- (NSArray<NSArray *> *)wordsOfClip:(VEClip *)clip from:(CGFloat)left
                                 to:(CGFloat)right
{
  VETranscript *transcript = [self.speech transcript];
  NSArray<VETranscriptItem *> *items = transcript.items;
  if ([items count] == 0)
    return @[];
  NSDictionary *attributes = [self wordAttributes];
  /* A few before what is seen: they may push the first ones on. */
  NSUInteger i = [transcript indexOfItemAtTime:
    MAX(clip.timelineStart, [self.layout timeForX: left] - 3.0)];
  if (i == NSNotFound)
    i = 0;
  double end = MIN(clip.timelineEnd, [self.layout timeForX: right]);
  NSMutableArray<NSArray *> *words = [NSMutableArray array];
  CGFloat free = -INFINITY;
  for (; i < [items count] && items[i].start < end; i++)
    {
      VETranscriptItem *item = items[i];
      if (item.isPause || item.isRemoved
          || ![item.clipID isEqualToString: clip.uniqueID])
        continue;
      CGFloat x = MAX(floor([self.layout xForTime: item.start]), free);
      free = x + kSpace
        + ceil([item.text sizeWithAttributes: attributes].width);
      if (free > left)
        [words addObject: @[ item.text, @(x) ]];
    }
  return words;
}

- (CGFloat)drawWordsOfClip:(VEClip *)clip inRect:(NSRect)rect
{
  if (self.speech == nil || self.layout.pixelsPerSecond < kLeastZoom
      || NSHeight(rect) < kLeastHeight)
    return 0.0;
  NSRect seen = NSIntersectionRect(rect, [self visibleRect]);
  if (NSIsEmptyRect(seen))
    return 0.0;
  NSArray<NSArray *> *words = [self wordsOfClip: clip from: NSMinX(seen)
                                             to: NSMaxX(seen)];
  if ([words count] == 0)
    return 0.0;
  NSDictionary *attributes = [self wordAttributes];
  CGFloat height = ceil([@"Ag" sizeWithAttributes: attributes].height) + 2.0;
  NSRect line = NSMakeRect(NSMinX(rect), NSMaxY(rect) - height,
                           NSWidth(rect), height);
  [NSGraphicsContext saveGraphicsState];
  [[NSBezierPath bezierPathWithRoundedRect: rect xRadius: 4 yRadius: 4]
    addClip];
  BOOL contrast = [[VEPreferences sharedPreferences] highContrast];
  [[NSColor colorWithCalibratedWhite: 0.0 alpha: contrast ? 1.0 : 0.45]
    setFill];
  NSRectFillUsingOperation(NSIntersectionRect(line, NSInsetRect(seen, -8, 0)),
                           NSCompositeSourceOver);
  for (NSArray *word in words)
    [word[0] drawAtPoint: NSMakePoint([word[1] doubleValue],
                                      NSMinY(line) + 1.0)
          withAttributes: attributes];
  [NSGraphicsContext restoreGraphicsState];
  return height;
}

@end
