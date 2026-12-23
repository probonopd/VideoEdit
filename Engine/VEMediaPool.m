/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMediaPool.h"
#import "VEMediaAsset.h"

#include <fcntl.h>
#include <math.h>
#include <string.h>
#include <unistd.h>

/* A decoder can be made ready for its next clip while another one plays,
 * if it is not needed for this long before it. */
static const double kApart = 3.0;
static const double kAhead = 2.5;

/* A decoder of Full HD video holds 30 to 60 MB, so only those stay open
 * that play and those that come next. MLT closes the one not used for
 * longest; the limit is one for all engines. */
static const int kFewestDecoders = 6;
static const int kMostDecoders = 40;

/* Every thread of a decoder has pictures of its own. Two are as good as one
 * for each processor: 23 instead of 21 ms a picture for two layers of Full
 * HD, where one takes 31. */
static const int kDecoderThreads = 2;

@interface VEPooledMedia : NSObject
{
@public
  mlt_producer producer;
  NSMutableIndexSet *used;
  int lastEnd;
  double lastOut;
  /* The frame its decoder was brought to for the next clip, or -1. */
  int readyFor;
}
@end

/* A clip of the graph and the medium it plays. */
typedef struct
{
  int first;
  int end;
  mlt_producer cut;
  VEPooledMedia *medium;
} VEPoolUse;

/* Brings decoders to where they will be needed, one after the other in a
 * thread of its own. */
@interface VEMediaPreparer : NSObject
{
  NSCondition *_condition;
  NSMutableArray<NSDictionary *> *_jobs;
  VEPooledMedia *_busy;
  BOOL _running;
  BOOL _stopping;
}
- (void)prepare:(VEPooledMedia *)medium frame:(int)frame size:(NSSize)size;
- (void)take:(VEPooledMedia *)medium;
- (void)stop;
@end

@implementation VEMediaPreparer

- (instancetype)init
{
  self = [super init];
  if (self)
    {
      _condition = [NSCondition new];
      _jobs = [NSMutableArray new];
    }
  return self;
}

- (void)dealloc
{
  [_condition release];
  [_jobs release];
  [super dealloc];
}

- (void)prepare:(VEPooledMedia *)medium frame:(int)frame size:(NSSize)size
{
  [_condition lock];
  [_jobs addObject: @{ @"medium": medium, @"frame": @(frame),
                       @"size": [NSValue valueWithSize: size] }];
  if (!_running)
    {
      _running = YES;
      [NSThread detachNewThreadSelector: @selector(run) toTarget: self
                             withObject: nil];
    }
  [_condition broadcast];
  [_condition unlock];
}

/* What has not begun is left to the one who asks. */
- (void)take:(VEPooledMedia *)medium
{
  [_condition lock];
  for (NSUInteger i = [_jobs count]; i-- > 0; )
    if (_jobs[i][@"medium"] == medium)
      [_jobs removeObjectAtIndex: i];
  while (_busy == medium)
    [_condition wait];
  [_condition unlock];
}

- (void)stop
{
  [_condition lock];
  _stopping = YES;
  [_jobs removeAllObjects];
  [_condition broadcast];
  while (_running)
    [_condition wait];
  [_condition unlock];
}

- (void)decode:(NSDictionary *)job
{
  VEPooledMedia *medium = job[@"medium"];
  NSSize size = [job[@"size"] sizeValue];
  mlt_producer_seek(medium->producer, [job[@"frame"] intValue]);
  mlt_frame frame = NULL;
  if (mlt_service_get_frame(MLT_PRODUCER_SERVICE(medium->producer), &frame, 0)
        != 0 || frame == NULL)
    return;
  uint8_t *image = NULL;
  mlt_image_format format = mlt_image_rgba;
  int width = (int) size.width, height = (int) size.height;
  mlt_frame_get_image(frame, &image, &format, &width, &height, 0);
  mlt_frame_close(frame);
}

- (void)run
{
  [_condition lock];
  while (!_stopping)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      if ([_jobs count] == 0)
        [_condition wait];
      else
        {
          NSDictionary *job = [[_jobs[0] retain] autorelease];
          _busy = job[@"medium"];
          [_jobs removeObjectAtIndex: 0];
          [_condition unlock];
          [self decode: job];
          [_condition lock];
          _busy = nil;
          [_condition broadcast];
        }
      /* Closing a medium can take a moment, and nobody has to wait. */
      [_condition unlock];
      [pool release];
      [_condition lock];
    }
  _running = NO;
  [_condition broadcast];
  [_condition unlock];
}

@end

@implementation VEPooledMedia
- (void)dealloc
{
  mlt_producer_close(producer);
  [used release];
  [super dealloc];
}
@end

/* An even number close to a size, not larger than the frame. */
static int VEEvenSize(int size, int frame)
{
  return size % 2 == 0 ? size : size < frame ? size + 1 : size - 1;
}

/* Asked for a small picture with transparency, FFmpeg's reader first
 * converts the whole picture of the file to RGBA and that is then scaled,
 * which for Full HD takes longer than decoding it. Large video that has no
 * transparency is therefore scaled as it is and converted afterwards, by
 * mlt_frame_get_image, to what was asked for. Small video costs little
 * either way and keeps its full colour resolution.
 *
 * MLT counts too few lines and columns of colour when a size is odd, and
 * shows strips of cyan and green for the last ones, so all sizes are even
 * here. This is asked for the size of the clip in the frame, before MLT adds
 * the black beside it. */
static int VEGetImageScaledFirst(mlt_frame frame, uint8_t **image,
                                 mlt_image_format *format, int *width,
                                 int *height, int writable)
{
  mlt_producer producer = mlt_frame_pop_service(frame);
  mlt_properties media = MLT_PRODUCER_PROPERTIES(producer);
  int w = mlt_properties_get_int(media, "meta.media.width");
  int h = mlt_properties_get_int(media, "meta.media.height");
  if (*format == mlt_image_rgba && w * h >= 1280 * 720
      && w % 2 == 0 && h % 2 == 0 && *width < w && *height < h
      && *width >= 16 && *height >= 16)
    {
      char name[64];
      snprintf(name, sizeof(name), "meta.media.%d.codec.pix_fmt",
               mlt_properties_get_int(media, "video_index"));
      const char *pixels = mlt_properties_get(media, name);
      if (pixels != NULL && (strcmp(pixels, "yuv420p") == 0
                             || strcmp(pixels, "yuvj420p") == 0
                             || strcmp(pixels, "yuv420p10le") == 0))
        {
          mlt_properties p = MLT_FRAME_PROPERTIES(frame);
          *format = mlt_image_yuv420p;
          *width =
            VEEvenSize(*width, mlt_properties_get_int(p, "resize_width"));
          *height =
            VEEvenSize(*height, mlt_properties_get_int(p, "resize_height"));
        }
    }
  return mlt_frame_get_image(frame, image, format, width, height, writable);
}

static mlt_frame VEScaleFirst(mlt_filter filter, mlt_frame frame)
{
  mlt_frame_push_service(frame, filter->child);
  mlt_frame_push_get_image(frame, VEGetImageScaledFirst);
  return frame;
}

/* Only for the picture on the screen: it is a filter of this process, and
 * marked like the loader's own ones it is not written into the film's
 * description. */
static void VEScaleBeforeConverting(mlt_producer producer)
{
  mlt_filter filter = mlt_filter_new();
  filter->process = VEScaleFirst;
  filter->child = producer;
  mlt_properties_set_int(MLT_FILTER_PROPERTIES(filter), "_loader", 1);
  mlt_producer_attach(producer, filter);
  /* Right before the filter that adds what is missing to the frame's size;
   * the loader gives one to every medium. */
  mlt_service service = MLT_PRODUCER_SERVICE(producer);
  int count = mlt_service_filter_count(service);
  for (int i = 0; i < count - 1; i++)
    {
      const char *name = mlt_properties_get(
        MLT_FILTER_PROPERTIES(mlt_service_filter(service, i)), "mlt_service");
      if (name != NULL && strcmp(name, "resize") == 0)
        {
          mlt_service_move_filter(service, count - 1, i);
          break;
        }
    }
  mlt_filter_close(filter);
}

/* Whether a file begins like one of the usual containers of video and
 * sound. */
static BOOL VEBeginsLikeMedia(const char *path)
{
  unsigned char head[12] = { 0 };
  int file = open(path, O_RDONLY);
  if (file < 0)
    return NO;
  ssize_t length = read(file, head, sizeof(head));
  close(file);
  return length == (ssize_t) sizeof(head)
    && (memcmp(head + 4, "ftyp", 4) == 0        // MP4, MOV
        || memcmp(head, "\x1A\x45\xDF\xA3", 4) == 0   // Matroska, WebM
        || memcmp(head, "RIFF", 4) == 0         // AVI, WAV
        || memcmp(head, "OggS", 4) == 0
        || memcmp(head, "fLaC", 4) == 0
        || memcmp(head, "ID3", 3) == 0);        // MP3
}

@implementation VEMediaPool
{
  mlt_profile _profile;
  VEMediaPurpose _purpose;
  NSMutableDictionary<NSString *, NSMutableArray<VEPooledMedia *> *> *_media;
  NSMutableData *_uses;   // VEPoolUse
  VEMediaPreparer *_preparer;
}

- (instancetype)initWithProfile:(mlt_profile)profile
                        purpose:(VEMediaPurpose)purpose
{
  self = [super init];
  if (self)
    {
      _profile = profile;
      _purpose = purpose;
      _media = [[NSMutableDictionary alloc] init];
      _uses = [[NSMutableData alloc] init];
      _preparer = [[VEMediaPreparer alloc] init];
    }
  return self;
}

- (void)dealloc
{
  [_preparer stop];
  [_preparer release];
  [_uses release];
  [_media release];
  [super dealloc];
}

- (void)forgetUses
{
  [_uses setLength: 0];
  for (NSArray<VEPooledMedia *> *all in [_media allValues])
    for (VEPooledMedia *medium in all)
      {
        [medium->used removeAllIndexes];
        medium->lastEnd = -1;
      }
}

/* How many media play in the same moment, at the most, with those that
 * are made ready meanwhile. */
- (int)decodersNeeded
{
  int ahead = (int) lrint(kAhead * mlt_profile_fps(_profile));
  const VEPoolUse *uses = [_uses bytes];
  NSUInteger count = [_uses length] / sizeof(VEPoolUse);
  int most = 0;
  /* It is most when one of them begins. */
  for (NSUInteger i = 0; i < count; i++)
    {
      int together = 0;
      for (NSUInteger j = 0; j < count; j++)
        together += uses[j].first - ahead <= uses[i].first
          && uses[i].first < uses[j].end;
      most = MAX(most, together);
    }
  return most;
}

- (void)closeUnused
{
  [self keepDecodersOpen: [self decodersNeeded]];
  for (NSString *key in [_media allKeys])
    {
      NSMutableArray<VEPooledMedia *> *all = _media[key];
      for (NSUInteger i = [all count]; i-- > 0; )
        if ([all[i]->used count] == 0)
          [all removeObjectAtIndex: i];
      if ([all count] == 0)
        [_media removeObjectForKey: key];
    }
}

- (NSUInteger)count
{
  NSUInteger count = 0;
  for (NSArray *all in [_media allValues])
    count += [all count];
  return count;
}

- (void)keepDecodersOpen:(int)needed
{
  /* The sound plays in an engine of its own, with files of its own. */
  int limit = MIN(kMostDecoders, MAX(kFewestDecoders, needed * 2));
  for (NSArray<VEPooledMedia *> *all in [_media allValues])
    for (VEPooledMedia *medium in all)
      {
        mlt_service_cache_set_size(MLT_PRODUCER_SERVICE(medium->producer),
                                   "producer_avformat", limit);
        return;
      }
}

- (void)limitMemoryOf:(mlt_producer)producer
{
  if (_purpose == VEMediaForExport)
    return;
  mlt_properties p = MLT_PRODUCER_PROPERTIES(producer);
  mlt_properties_set_int(p, "threads", kDecoderThreads);
  /* Pictures it keeps, at their full size. The engine keeps the small ones
   * it showed itself. */
  mlt_properties_set_int(p, "cache", 1);
}

/* MLT opens a file three times and decodes its beginning to learn what is
 * in it, which takes half a second for Full HD. That the program found out
 * when the file was imported, so MLT need not look into it before it is
 * played. Whether the file is still the same is only known by its
 * beginning; anything unusual is opened at once. */
- (mlt_producer)producerOpenedLater:(NSString *)resource
                              asset:(VEMediaAsset *)asset
{
  if (asset.mediaType == VEMediaTypeImage || asset.durationSeconds <= 0.0
      || !VEBeginsLikeMedia([resource fileSystemRepresentation]))
    return NULL;
  mlt_producer producer = mlt_factory_producer(_profile, NULL,
    [[@"avformat-novalidate:" stringByAppendingString: resource]
      fileSystemRepresentation]);
  if (producer == NULL)
    return NULL;
  mlt_properties p = MLT_PRODUCER_PROPERTIES(producer);
  int frames = MAX(1, (int) lrint(asset.durationSeconds
                                  * mlt_profile_fps(_profile)));
  mlt_properties_set_int(p, "length", frames);
  mlt_producer_set_in_and_out(producer, 0, frames - 1);
  /* The first stream of each kind. Without these it would look for both in
   * the stream number 0. */
  mlt_properties_set_int(p, "astream", 0);
  if (asset.mediaType == VEMediaTypeAudio || _purpose == VEMediaForSound)
    mlt_properties_set_int(p, "video_index", -1);
  else
    mlt_properties_set_int(p, "vstream", 0);
  return producer;
}

- (VEPooledMedia *)mediumOf:(NSArray<VEPooledMedia *> *)all
                     forUse:(VEMediaUse)use
{
  double fps = mlt_profile_fps(_profile);
  /* The parts of a split clip go on where the one before ends. */
  for (VEPooledMedia *medium in all)
    if (medium->lastEnd == use.first
        && fabs(medium->lastOut - use.mediaIn) * fps < 0.5
        && ![medium->used intersectsIndexesInRange:
               NSMakeRange(use.first, use.end - use.first)])
      return medium;
  int apart = (int) lrint(kApart * fps);
  int first = MAX(0, use.first - apart);
  for (VEPooledMedia *medium in all)
    if (![medium->used intersectsIndexesInRange:
            NSMakeRange(first, use.end + apart - first)])
      return medium;
  return nil;
}

- (mlt_producer)newCutOfService:(NSString *)service
                       resource:(NSString *)resource
                     properties:(NSDictionary<NSString *, NSNumber *> *)properties
                          asset:(VEMediaAsset *)asset
                            use:(VEMediaUse)use
{
  NSMutableString *key = [NSMutableString stringWithFormat: @"%@|%@",
                                          service ?: @"", resource];
  for (NSString *name in [[properties allKeys]
                           sortedArrayUsingSelector: @selector(compare:)])
    [key appendFormat: @"|%@=%@", name, properties[name]];
  VEPooledMedia *medium = [self mediumOf: _media[key] forUse: use];
  if (medium == nil)
    {
      mlt_producer producer = NULL;
      if (asset != nil)
        producer = [self producerOpenedLater: resource asset: asset];
      if (producer == NULL)
        producer = mlt_factory_producer(_profile,
                                        service ? service.UTF8String : NULL,
                                        resource.fileSystemRepresentation);
      if (producer == NULL)
        return NULL;
      for (NSString *name in properties)
        mlt_properties_set_int(MLT_PRODUCER_PROPERTIES(producer),
                               name.UTF8String,
                               [properties[name] intValue]);
      VEScaleBeforeConverting(producer);
      [self limitMemoryOf: producer];
      medium = [[VEPooledMedia new] autorelease];
      medium->producer = producer;
      medium->used = [NSMutableIndexSet new];
      medium->readyFor = -1;
      if (_media[key] == nil)
        _media[key] = [NSMutableArray array];
      [_media[key] addObject: medium];
    }
  [medium->used addIndexesInRange:
    NSMakeRange(use.first, use.end - use.first)];
  medium->lastEnd = use.end;
  medium->lastOut = use.mediaOut;
  VEPoolUse noted = { use.first, use.end,
    mlt_producer_cut(medium->producer, 0,
                     mlt_producer_get_length(medium->producer) - 1), medium };
  [_uses appendBytes: &noted length: sizeof(noted)];
  return noted.cut;
}

- (void)takeMediaOfFrame:(int)frame
{
  const VEPoolUse *uses = [_uses bytes];
  NSUInteger count = [_uses length] / sizeof(VEPoolUse);
  for (NSUInteger i = 0; i < count; i++)
    if (uses[i].first <= frame && frame < uses[i].end
        && uses[i].medium->readyFor >= 0)
      {
        [_preparer take: uses[i].medium];
        uses[i].medium->readyFor = -1;
      }
}

- (void)prepareAfterFrame:(int)frame width:(int)width height:(int)height
{
  int last = frame + (int) lrint(kAhead * mlt_profile_fps(_profile));
  const VEPoolUse *uses = [_uses bytes];
  NSUInteger count = [_uses length] / sizeof(VEPoolUse);
  for (NSUInteger i = 0; i < count; i++)
    {
      VEPooledMedia *medium = uses[i].medium;
      /* What plays until then is not taken away. */
      if (uses[i].first <= frame || uses[i].first > last
          || [medium->used intersectsIndexesInRange:
                NSMakeRange(frame, uses[i].first - frame)])
        continue;
      int start = mlt_producer_get_in(uses[i].cut);
      if (medium->readyFor == start)
        continue;
      medium->readyFor = start;
      [_preparer prepare: medium frame: start size: NSMakeSize(width, height)];
    }
}

@end
