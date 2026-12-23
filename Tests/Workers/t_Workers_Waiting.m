/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Where nothing happens in a recording: found when the picture stands
 * still, with a blinking text cursor too, but not while somebody types,
 * speaks or clicks. */

#import <Foundation/Foundation.h>
#include <math.h>
#include <stdlib.h>
#import "Testing.h"
#import "VEInputEvents.h"
#import "VEWaitingFinder.h"

static NSString *folder;

static NSString *Make(NSString *name, NSString *arguments)
{
  NSString *path = [folder stringByAppendingPathComponent: name];
  system([[NSString stringWithFormat: @"ffmpeg -v error -y %@ '%@'",
           arguments, path] UTF8String]);
  return path;
}

static NSString *Text(NSArray<NSArray<NSNumber *> *> *ranges)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in ranges)
    [parts addObject: [NSString stringWithFormat: @"%.1f-%.1f",
      [range[0] doubleValue], [range[1] doubleValue]]];
  return [parts componentsJoinedByString: @" "];
}

static NSString *Find(NSString *picture, NSArray *sounds, NSString *clicks)
{
  NSMutableArray *events = [NSMutableArray array];
  for (NSString *time in [clicks componentsSeparatedByString: @" "])
    if ([time length] > 0)
      {
        VEInputEvent *event = [[VEInputEvent new] autorelease];
        event.kind = VEInputEventClick;
        event.time = [time doubleValue];
        [events addObject: event];
      }
  NSError *error = nil;
  NSArray *found = [VEWaitingFinder waitingInRecording: picture
    sounds: sounds
    events: [[[VEInputEvents alloc] initWithEvents: events
              pictureSize: NSMakeSize(640, 400)] autorelease]
      from: 0.0 to: 20.0 task: nil error: &error];
  return found == nil ? [error localizedDescription] : Text(found);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
             [[NSUUID UUID] UUIDString]];
  [[NSFileManager defaultManager] createDirectoryAtPath: folder
    withIntermediateDirectories: YES attributes: nil error: NULL];

  /* A cursor that blinks all the time, letters typed from 8 s to 12 s and
   * a window that opens at 16 s. */
  NSString *encode = @"-c:v libx264 -preset ultrafast -crf 16 "
    @"-pix_fmt yuv420p";
  NSString *picture = Make(@"p.mkv", [NSString stringWithFormat:
    @"-f lavfi -i color=white:s=640x400:r=30:d=20 -vf "
    @"\"drawbox=x=100:y=100:w=2:h=16:c=black:t=fill:"
    @"enable='lt(mod(t,1),0.5)',"
    @"drawbox=x=120:y=200:w=6:h=9:c=black:t=fill:enable='gte(t,8)',"
    @"drawbox=x=130:y=200:w=6:h=9:c=black:t=fill:enable='gte(t,9)',"
    @"drawbox=x=140:y=200:w=6:h=9:c=black:t=fill:enable='gte(t,10)',"
    @"drawbox=x=150:y=200:w=6:h=9:c=black:t=fill:enable='gte(t,11)',"
    @"drawbox=x=160:y=200:w=6:h=9:c=black:t=fill:enable='gte(t,12)',"
    @"drawbox=x=300:y=50:w=200:h=200:c=gray:t=fill:enable='gte(t,16)'\" %@",
    encode]);
  NSString *all = Find(picture, @[], @"");
  PASS_EQUAL(all, @"0.5-6.8 12.5-14.8 16.5-18.8",
             "waiting is found around typing and a window that opens");
  PASS_EQUAL(Find(picture, @[], @"4 13"),
             @"0.5-3.0 4.5-6.8 16.5-18.8",
             "a click is no waiting");

  /* Somebody speaks from 1 s to 6 s, over a quiet noise. */
  NSString *voice = Make(@"v.mka", @"-f lavfi -i "
    @"anoisesrc=d=20:a=0.001:r=48000 -f lavfi -i sine=300:d=20:r=48000 "
    @"-filter_complex \"[1]volume=2:enable='between(t,1,6)',"
    @"volume=0:enable='not(between(t,1,6))'[s];[0][s]amix=2:normalize=0\" "
    @"-c:a flac");
  PASS_EQUAL(Find(picture, @[ voice ], @""), @"12.5-14.8 16.5-18.8",
             "neither is speech, but the noise of the room is");
  PASS([Find([folder stringByAppendingPathComponent: @"none.mkv"], @[], @"")
         hasPrefix: @"none.mkv"], "a file that is gone is an error");

  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}
