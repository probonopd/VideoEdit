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

  /* Deserialization builds brand new clip objects, which is exactly the
     deep-copy independence paste should have. They get names of their own
     too: with the ID of the copied clip, a change to the pasted one would
     land on the original. */
  NSMutableArray *out =
    [NSMutableArray arrayWithCapacity:[pl count]];
  for (NSDictionary *d in pl)
    {
      if ([d isKindOfClass:[NSDictionary class]] == NO)
        continue;
      VEClip *clip = [VEClip clipWithSerializedRepresentation:d];
      clip.uniqueID = [[NSUUID UUID] UUIDString];
      [out addObject:clip];
    }
  return out;
}

@end
