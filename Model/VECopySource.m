/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECopySource.h"

@implementation VECopySource
{
  /* Of every packet in decoding order, the number of its picture. */
  NSInteger *_shown;
  /* Of every picture: where it is decoded, its time, key picture or not. */
  NSInteger *_decoded;
  double *_times;
  BOOL *_keys;
  /* Before picture n: the bytes of all packets of the pictures below n. */
  double *_bytesBefore;
  /* Entry n: the first n packets are the pictures 0 to n - 1. */
  BOOL *_whole;
  /* Of every picture: a key picture that nothing later looks behind. */
  BOOL *_confirmed;
  BOOL _isPiece;
}

+ (NSString *)probeEntries
{
  return @"stream=index,codec_name,profile,level,width,height,"
         @"sample_aspect_ratio,pix_fmt,r_frame_rate,color_range,color_space,"
         @"color_transfer,color_primaries,field_order"
         @":stream_disposition=attached_pic:stream_side_data=rotation"
         @":stream_tags=rotate"
         @":packet=stream_index,pts_time,dts_time,size,flags";
}

static NSDictionary<NSString *, NSString *> *Fields(NSString *line)
{
  NSMutableDictionary *fields = [NSMutableDictionary dictionary];
  for (NSString *part in [line componentsSeparatedByString: @"|"])
    {
      NSRange equals = [part rangeOfString: @"="];
      if (equals.location != NSNotFound)
        fields[[part substringToIndex: equals.location]] =
          [part substringFromIndex: NSMaxRange(equals)];
    }
  return fields;
}

typedef struct { double time; NSInteger order; double size; BOOL key; } Packet;

static int ByTime(const void *a, const void *b)
{
  const Packet *one = a, *other = b;
  if (one->time != other->time)
    return one->time < other->time ? -1 : 1;
  return one->order < other->order ? -1 : one->order > other->order;
}

+ (instancetype)sourceWithPath:(NSString *)path
                   probeOutput:(NSString *)output
{
  VECopySource *source = [[self new] autorelease];
  source->_path = [path copy];
  [source read: output ?: @""];
  return source;
}

+ (instancetype)pieceWithPath:(NSString *)path
                  probeOutput:(NSString *)output
                rateNumerator:(NSInteger)numerator
              rateDenominator:(NSInteger)denominator
{
  VECopySource *source = [[self new] autorelease];
  source->_path = [path copy];
  source->_rateNumerator = numerator;
  source->_rateDenominator = denominator;
  source->_isPiece = YES;
  [source read: output ?: @""];
  return source;
}

- (void)read:(NSString *)output
{
  NSMutableArray<NSDictionary *> *streams = [NSMutableArray array];
  NSArray<NSString *> *lines = [output componentsSeparatedByString: @"\n"];
  Packet *packets = malloc(sizeof(Packet) * MAX((NSUInteger)1, [lines count]));
  NSInteger count = 0;
  BOOL timeless = NO, rotated = NO, hidden = NO;
  NSString *first = nil;

  for (NSString *line in lines)
    {
      if ([line hasPrefix: @"stream|"])
        {
          NSDictionary *fields = Fields(line);
          if (![fields[@"disposition:attached_pic"] isEqualToString: @"1"])
            [streams addObject: fields];
          /* A stream that is to be shown turned says so in a tag or in
           * side data, whose field is named after the kind of data. */
          for (NSString *name in fields)
            if (([name isEqualToString: @"tag:rotate"]
                 || [name hasSuffix: @"rotation"])
                && [fields[name] doubleValue] != 0.0)
              rotated = YES;
        }
      else if ([line hasPrefix: @"side_data|"])
        rotated = rotated || [Fields(line)[@"rotation"] doubleValue] != 0.0;
      else if ([line hasPrefix: @"packet|"])
        {
          NSDictionary *fields = Fields(line);
          if (first == nil)
            first = [fields[@"stream_index"] copy];
          /* The packets of the first picture stream only, which is the one
           * that the engine shows. */
          if (![fields[@"stream_index"] isEqualToString: first])
            continue;
          NSString *time = fields[@"pts_time"];
          if ([time length] == 0 || [time isEqualToString: @"N/A"])
            timeless = YES;
          packets[count].time = [time doubleValue];
          packets[count].order = count;
          packets[count].size = [fields[@"size"] doubleValue];
          packets[count].key = [fields[@"flags"] hasPrefix: @"K"];
          /* A packet that the file tells its player not to show: the
           * pictures are counted differently by everything that obeys. */
          if ([fields[@"flags"] rangeOfString: @"D"].location != NSNotFound)
            hidden = YES;
          count++;
        }
    }
  [first release];

  NSDictionary *stream = [streams firstObject];
  _codec = [stream[@"codec_name"] copy];
  _profile = [stream[@"profile"] copy];
  _level = [stream[@"level"] integerValue];
  _width = [stream[@"width"] integerValue];
  _height = [stream[@"height"] integerValue];
  _pixelFormat = [stream[@"pix_fmt"] copy];
  NSArray *rate = [stream[@"r_frame_rate"] componentsSeparatedByString: @"/"];
  if (!_isPiece)
    {
      _rateNumerator = [[rate firstObject] integerValue];
      _rateDenominator = [rate count] > 1 ? [rate[1] integerValue] : 1;
    }
  _colorRange = [stream[@"color_range"] ?: @"unknown" copy];
  _colorSpace = [stream[@"color_space"] ?: @"unknown" copy];
  _colorTransfer = [stream[@"color_transfer"] ?: @"unknown" copy];
  _colorPrimaries = [stream[@"color_primaries"] ?: @"unknown" copy];

  NSString *shape = stream[@"sample_aspect_ratio"];
  _saysPixelsAreSquare = [shape isEqualToString: @"1:1"];
  NSString *fields = stream[@"field_order"];
  NSString *reason = nil;
  if (stream == nil)
    reason = @"it has no pictures that can be read";
  else if ([streams count] > 1)
    reason = @"it has more than one picture stream";
  else if (count == 0)
    reason = @"its packets cannot be listed";
  else if (timeless)
    reason = @"a picture has no time";
  else if (_rateNumerator <= 0 || _rateDenominator <= 0)
    reason = @"its frame rate is unknown";
  else if (shape != nil && ![@[ @"1:1", @"0:1", @"N/A" ] containsObject: shape])
    reason = @"its pixels are not square";
  else if (!_isPiece && fields != nil
           && ![fields isEqualToString: @"progressive"])
    reason = @"its pictures are interlaced, or do not say";
  else if (rotated)
    reason = @"its pictures are stored turned";
  else if (hidden)
    reason = @"it stores pictures that it does not show (an edit list)";

  if (reason == nil)
    {
      _frameCount = count;
      _shown = calloc(count, sizeof(NSInteger));
      _decoded = calloc(count, sizeof(NSInteger));
      _times = calloc(count, sizeof(double));
      _keys = calloc(count, sizeof(BOOL));
      _bytesBefore = calloc(count + 1, sizeof(double));
      _whole = calloc(count + 1, sizeof(BOOL));
      qsort(packets, count, sizeof(Packet), ByTime);
      double step = (double)_rateDenominator / _rateNumerator;
      for (NSInteger n = 0; n < count && reason == nil; n++)
        {
          _shown[packets[n].order] = n;
          _decoded[n] = packets[n].order;
          _times[n] = packets[n].time;
          _keys[n] = packets[n].key;
          _bytesBefore[n + 1] = _bytesBefore[n] + packets[n].size;
          /* A container that counts in milliseconds is off by half of one;
           * a picture that came late or is missing by a whole step. */
          if (fabs(packets[n].time - packets[0].time - n * step)
              > MAX(0.002, 0.2 * step))
            reason = [NSString stringWithFormat:
              @"picture %ld is not where an even frame rate has it "
              @"(a variable frame rate, or pictures are missing)", (long)n];
        }
      NSInteger highest = -1;
      _whole[0] = YES;
      for (NSInteger d = 0; d < count; d++)
        {
          highest = MAX(highest, _shown[d]);
          _whole[d + 1] = highest == d;
          _reorderDepth = MAX(_reorderDepth, d - _shown[d]);
        }
      /* A key picture that pictures stored after it are shown before: a
       * player that jumps to it cannot show those, and one that is strict
       * stops there. The file plays like that already, but a film of ours
       * does not get it. */
      for (NSInteger n = 0; n < count && reason == nil && !_isPiece; n++)
        if (_keys[n] && !(_decoded[n] == n && _whole[n]))
          reason = [NSString stringWithFormat: @"picture %ld begins an open "
            @"group of pictures, which not every player can jump to",
            (long)n];
    }
  free(packets);
  if (reason != nil)
    _frameCount = 0;
  _reasonAgainstCopying = [reason copy];
}

- (void)dealloc
{
  free(_shown);
  free(_decoded);
  free(_times);
  free(_keys);
  free(_bytesBefore);
  free(_whole);
  free(_confirmed);
  [_path release];
  [_codec release];
  [_profile release];
  [_pixelFormat release];
  [_colorRange release];
  [_colorSpace release];
  [_colorTransfer release];
  [_colorPrimaries release];
  [_reasonAgainstCopying release];
  [_parameterSetsID release];
  [_continuingEncoderArguments release];
  [super dealloc];
}

- (double)firstTime
{
  return _frameCount > 0 ? _times[0] : 0.0;
}

- (double)timeOfFrame:(NSInteger)frame
{
  if (frame < 0 || frame >= _frameCount)
    [NSException raise: NSRangeException
                format: @"%@ has no picture %ld", _path, (long)frame];
  return _times[frame];
}

- (BOOL)canBeginAtFrame:(NSInteger)frame
{
  return frame >= 0 && frame < _frameCount && _keys[frame]
         && (_isPiece || (_confirmed != NULL && _confirmed[frame]))
         && _decoded[frame] == frame && _whole[frame];
}

- (void)confirmKeyPicturesAtTimes:(NSArray<NSNumber *> *)times
{
  if (_frameCount == 0)
    return;
  free(_confirmed);
  _confirmed = calloc(_frameCount, sizeof(BOOL));
  NSArray<NSNumber *> *sorted =
    [times sortedArrayUsingSelector: @selector(compare:)];
  double near = MAX(0.002, 0.2 * _rateDenominator / _rateNumerator);
  NSUInteger next = 0;
  for (NSInteger n = 0; n < _frameCount; n++)
    {
      while (next < [sorted count]
             && [sorted[next] doubleValue] < _times[n] - near)
        next++;
      _confirmed[n] = _keys[n] && next < [sorted count]
        && fabs([sorted[next] doubleValue] - _times[n]) <= near;
    }
}

- (void)refuse:(NSString *)reason
{
  [_reasonAgainstCopying release];
  _reasonAgainstCopying = [reason copy];
  _frameCount = 0;
}

- (BOOL)canEndBeforeFrame:(NSInteger)frame
{
  return frame >= 0 && frame <= _frameCount && _whole[frame];
}

- (NSInteger)beginningAtOrAfterFrame:(NSInteger)frame
{
  for (NSInteger n = MAX((NSInteger)0, frame); n < _frameCount; n++)
    if ([self canBeginAtFrame: n])
      return n;
  return NSNotFound;
}

- (NSInteger)endAtOrBeforeFrame:(NSInteger)frame
{
  for (NSInteger n = MIN(frame, _frameCount); n > 0; n--)
    if (_whole[n])
      return n;
  return 0;
}

- (double)bitrateFromFrame:(NSInteger)first count:(NSInteger)count
{
  if (first < 0 || count <= 0 || first + count > _frameCount)
    [NSException raise: NSRangeException
                format: @"%@ has no pictures %ld+%ld", _path, (long)first,
                        (long)count];
  double seconds = (double)count * _rateDenominator / _rateNumerator;
  return (_bytesBefore[first + count] - _bytesBefore[first]) * 8.0 / seconds;
}

@end

@implementation VECopySource (Stream)

/* Calls the block with each unit of the stream, without its start code. */
static void EachUnit(NSData *stream,
                     BOOL (^unit)(const uint8_t *bytes, NSUInteger length))
{
  const uint8_t *p = [stream bytes];
  NSUInteger length = [stream length];
  NSUInteger start = NSNotFound;
  for (NSUInteger i = 0; i + 3 <= length; i++)
    {
      if (p[i] != 0 || p[i + 1] != 0 || p[i + 2] != 1)
        continue;
      if (start != NSNotFound)
        {
          NSUInteger end = i;
          while (end > start && p[end - 1] == 0)
            end--;
          if (end > start && !unit(p + start, end - start))
            return;
        }
      start = i + 3;
      i += 2;
    }
  if (start != NSNotFound && start < length)
    unit(p + start, length - start);
}

+ (BOOL)hasOneParameterSetOfEachKindInAnnexB:(NSData *)sets
                                       codec:(NSString *)codec
{
  BOOL hevc = [codec isEqualToString: @"hevc"];
  NSMutableDictionary<NSNumber *, NSData *> *known =
    [NSMutableDictionary dictionary];
  __block BOOL one = YES;
  EachUnit(sets, ^BOOL(const uint8_t *bytes, NSUInteger length) {
    int type = hevc ? (bytes[0] >> 1) & 0x3f : bytes[0] & 0x1f;
    if (hevc ? (type < 32 || type > 34) : (type != 7 && type != 8))
      return YES;
    NSData *set = [NSData dataWithBytes: bytes length: length];
    if (known[@(type)] == nil)
      known[@(type)] = set;
    else if (![known[@(type)] isEqualToData: set])
      one = NO;
    return one;
  });
  return one && [known count] == (hevc ? 3 : 2);
}

+ (NSData *)parameterSetsInAnnexB:(NSData *)stream
{
  NSMutableData *sets = [NSMutableData data];
  NSMutableSet<NSData *> *seen = [NSMutableSet set];
  EachUnit(stream, ^BOOL(const uint8_t *bytes, NSUInteger length) {
    int type = bytes[0] & 0x1f;
    /* The first picture's own data ends the search. */
    if (type == 1 || type == 5)
      return NO;
    if (type == 7 || type == 8)
      {
        NSData *set = [NSData dataWithBytes: bytes length: length];
        if (![seen containsObject: set])
          {
            static const uint8_t code[] = { 0, 0, 0, 1 };
            [seen addObject: set];
            [sets appendBytes: code length: 4];
            [sets appendData: set];
          }
      }
    return YES;
  });
  return [sets length] > 0 ? sets : nil;
}

+ (NSDictionary<NSString *, NSString *> *)x264OptionsInAnnexB:(NSData *)stream
{
  __block NSDictionary *found = nil;
  EachUnit(stream, ^BOOL(const uint8_t *bytes, NSUInteger length) {
    int type = bytes[0] & 0x1f;
    if (type == 1 || type == 5)
      return NO;
    if (type != 6)
      return YES;
    NSString *text = [[[NSString alloc] initWithBytes: bytes length: length
      encoding: NSISOLatin1StringEncoding] autorelease];
    NSRange x264 = [text rangeOfString: @"x264 - core "];
    NSRange options = [text rangeOfString: @" options: "];
    if (x264.location == NSNotFound || options.location == NSNotFound)
      return YES;
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    values[@"core"] = [[[text substringFromIndex: NSMaxRange(x264)]
      componentsSeparatedByString: @" "] firstObject];
    NSString *list = [text substringFromIndex: NSMaxRange(options)];
    NSRange end = [list rangeOfCharacterFromSet:
      [NSCharacterSet characterSetWithRange: NSMakeRange(0, 32)]];
    if (end.location != NSNotFound)
      list = [list substringToIndex: end.location];
    for (NSString *option in [list componentsSeparatedByString: @" "])
      {
        NSRange equals = [option rangeOfString: @"="];
        if (equals.location != NSNotFound)
          values[[option substringToIndex: equals.location]] =
            [option substringFromIndex: NSMaxRange(equals)];
      }
    found = values;
    return NO;
  });
  return found;
}

+ (NSString *)x264ParametersForOptions:(NSDictionary<NSString *, NSString *> *)options
                                 level:(NSInteger)level
{
  /* What decides the parameter sets: the tools that are used, how many
   * pictures are kept and how far they are reordered, and the quantizer
   * that the picture set starts from, which is the constant quality where
   * one was asked for and 26 with a bitrate. The level is said and not
   * worked out again from the bitrate. The offset of the colour planes is
   * not said: x264 notes the one it worked out from how hard it looks for
   * detail (subme, psy, trellis), so it is given those instead. */
  NSDictionary *names = @{ @"cabac": @"cabac", @"ref": @"ref",
    @"bframes": @"bframes", @"b_pyramid": @"b-pyramid",
    @"weightp": @"weightp", @"weightb": @"weightb", @"8x8dct": @"8x8dct",
    @"cqm": @"cqm", @"subme": @"subme", @"psy": @"psy",
    @"psy_rd": @"psy-rd", @"trellis": @"trellis",
    @"constrained_intra": @"constrained-intra", @"open_gop": @"open-gop",
    @"interlaced": @"interlaced", @"bluray_compat": @"bluray-compat",
    @"intra_refresh": @"intra-refresh", @"mixed_ref": @"mixed-refs",
    @"direct": @"direct" };
  NSString *control = options[@"rc"];
  if (options[@"cabac"] == nil || options[@"ref"] == nil || control == nil
      || level <= 0
      || ![options[@"interlaced"] ?: @"0" isEqualToString: @"0"]
      || ![options[@"intra_refresh"] ?: @"0" isEqualToString: @"0"]
      || ![options[@"open_gop"] ?: @"0" isEqualToString: @"0"]
      || ![options[@"cqm"] ?: @"0" isEqualToString: @"0"])
    return nil;
  NSMutableArray<NSString *> *parameters = [NSMutableArray array];
  for (NSString *name in [[names allKeys]
                           sortedArrayUsingSelector: @selector(compare:)])
    {
      NSString *value = options[name];
      if (value == nil)
        continue;
      if ([name isEqualToString: @"cqm"])
        value = @"flat";
      else if ([name isEqualToString: @"psy_rd"])
        value = [value stringByReplacingOccurrencesOfString: @":"
                                                 withString: @","];
      else if ([name isEqualToString: @"direct"])
        value = @{ @"0": @"none", @"1": @"spatial", @"2": @"temporal",
                   @"3": @"auto" }[value] ?: @"spatial";
      [parameters addObject: [NSString stringWithFormat: @"%@=%@",
                                       names[name], value]];
    }
  [parameters addObject: [NSString stringWithFormat: @"level=%ld.%ld",
                                   (long)level / 10, (long)level % 10]];
  if ([control isEqualToString: @"crf"] && options[@"crf"] != nil)
    [parameters addObject: [@"crf=" stringByAppendingString: options[@"crf"]]];
  else if ([control isEqualToString: @"cqp"] && options[@"qp"] != nil)
    [parameters addObject: [@"qp=" stringByAppendingString: options[@"qp"]]];
  else if (![@[ @"abr", @"2pass", @"cbr" ] containsObject: control])
    return nil;
  return [parameters componentsJoinedByString: @":"];
}

@end
