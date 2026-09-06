/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETimelinePasteboard.h"
#import <AppKit/AppKit.h>

NSString * const VETimelinePasteboardType = @"org.gershwin.videoclip";

@implementation VETimelinePasteboard

+ (void)copyClips:(NSArray<VEClip *> *)clips
{
  if (clips == nil || [clips count] == 0)
    return;

  NSMutableArray *dicts =
    [NSMutableArray arrayWithCapacity:[clips count]];
  for (VEClip *c in clips)
    [dicts addObject:[c serializedRepresentation]];

  NSData *data =
    [NSPropertyListSerialization dataWithPropertyList:dicts
                                               format:NSPropertyListXMLFormat_v1_0
                                              options:0
                                                error:NULL];
  if (data == nil)
    return;

  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  [pb declareTypes:@[ VETimelinePasteboardType ] owner:nil];
  [pb setData:data forType:VETimelinePasteboardType];
}

+ (NSArray<VEClip *> *)clipsFromPasteboard
{
  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  NSData *data = [pb dataForType:VETimelinePasteboardType];
  if (data == nil)
    return @[];

  NSArray *pl =
    [NSPropertyListSerialization propertyListWithData:data
                                              options:NSPropertyListImmutable
                                               format:NULL
                                                error:NULL];
  if ([pl isKindOfClass:[NSArray class]] == NO)
    return @[];

  /* deserialization builds brand new clip objects, which is exactly the
     deep-copy independence paste should have */
  NSMutableArray *out =
    [NSMutableArray arrayWithCapacity:[pl count]];
  for (NSDictionary *d in pl)
    {
      if ([d isKindOfClass:[NSDictionary class]] == NO)
        continue;
      [out addObject:[VEClip clipWithSerializedRepresentation:d]];
    }
  return out;
}

@end
