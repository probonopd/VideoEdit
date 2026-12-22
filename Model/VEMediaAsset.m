/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMediaAsset.h"

@implementation VEMediaAsset

@synthesize uniqueID = _uniqueID;
@synthesize name = _name;
@synthesize fileURL = _fileURL;
@synthesize mediaType = _mediaType;
@synthesize durationSeconds = _durationSeconds;
@synthesize width = _width;
@synthesize height = _height;
@synthesize framesPerSecond = _framesPerSecond;
@synthesize hasAudio = _hasAudio;
@synthesize audioSampleRate = _audioSampleRate;
@synthesize audioChannels = _audioChannels;
@synthesize thumbnailPath = _thumbnailPath;
@synthesize fileSizeBytes = _fileSizeBytes;
@synthesize creationDate = _creationDate;
@synthesize proxyURL = _proxyURL;
@synthesize metadata = _metadata;

- (void)dealloc
{
  [_uniqueID release];
  [_name release];
  [_fileURL release];
  [_thumbnailPath release];
  [_creationDate release];
  [_proxyURL release];
  [_metadata release];
  [super dealloc];
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      /* every asset needs a stable identity for clip references and
       * relinking after save/load */
      _uniqueID = [[[NSUUID UUID] UUIDString] copy];
      _metadata = [@{} copy];
    }
  return self;
}

+ (instancetype)assetWithSerializedRepresentation:(NSDictionary *)dict
{
  VEMediaAsset *a = [[self alloc] init];
  if (dict != nil)
    [a applySerializedValues: dict];
  return a;
}

- (void)applySerializedValues:(NSDictionary *)d
{
  NSString *uid = d[@"unique-id"];
  if (uid != nil)
    _uniqueID = [uid copy];
  _name = [d[@"name"] copy];
  NSString *path = d[@"file-path"];
  if (path != nil)
    _fileURL = [[NSURL fileURLWithPath: path] copy];
  else if (d[@"file-url"] != nil)
    _fileURL = [[NSURL URLWithString: d[@"file-url"]] copy];
  _mediaType = (VEMediaType)[d[@"media-type"] integerValue];

  _durationSeconds = [d[@"duration-seconds"] doubleValue];
  _width = [d[@"width"] intValue];
  _height = [d[@"height"] intValue];
  _framesPerSecond = [d[@"frames-per-second"] doubleValue];
  _hasAudio = [d[@"has-audio"] boolValue];
  _audioSampleRate = [d[@"audio-sample-rate"] intValue];
  _audioChannels = [d[@"audio-channels"] intValue];
  _thumbnailPath = [d[@"thumbnail-path"] copy];
  _fileSizeBytes = [d[@"file-size-bytes"] longLongValue];

  NSNumber *created = d[@"creation-date"];
  if (created != nil)
    _creationDate =
      [[NSDate dateWithTimeIntervalSinceReferenceDate:
                       created.doubleValue] copy];

  NSString *proxyPath = d[@"proxy-path"];
  if (proxyPath != nil)
    _proxyURL = [[NSURL fileURLWithPath: proxyPath] copy];

  /* stored verbatim; importer guarantees plist-safe values */
  NSDictionary *meta = d[@"metadata"];
  if (meta == nil)
    _metadata = [@{} copy];
  else
    {
      NSMutableDictionary *clean = [NSMutableDictionary dictionary];
      for (id key in meta)
        clean[[key description]] = meta[key];
      _metadata = [clean copy];
    }
}

- (NSDictionary *)serializedRepresentation
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  d[@"unique-id"] = _uniqueID;
  if (_name != nil)
    d[@"name"] = _name;
  if (_fileURL.isFileURL)
    d[@"file-path"] = _fileURL.path;
  else if (_fileURL != nil)
    d[@"file-url"] = _fileURL.absoluteString;
  d[@"media-type"] = @(_mediaType);
  d[@"duration-seconds"] = @(_durationSeconds);
  d[@"width"] = @(_width);
  d[@"height"] = @(_height);
  d[@"frames-per-second"] = @(_framesPerSecond);
  d[@"has-audio"] = @(_hasAudio);
  d[@"audio-sample-rate"] = @(_audioSampleRate);
  d[@"audio-channels"] = @(_audioChannels);
  if (_thumbnailPath != nil)
    d[@"thumbnail-path"] = _thumbnailPath;
  d[@"file-size-bytes"] = @(_fileSizeBytes);
  if (_creationDate != nil)
    d[@"creation-date"] = @([_creationDate timeIntervalSinceReferenceDate]);
  if (_proxyURL != nil && _proxyURL.isFileURL)
    d[@"proxy-path"] = _proxyURL.path;
  if (_metadata != nil && [_metadata count] > 0)
    d[@"metadata"] = _metadata;
  return d;
}

- (id)copyWithZone:(NSZone *)zone
{
  VEMediaAsset *copy = [[VEMediaAsset allocWithZone: zone] init];
  copy->_uniqueID = [_uniqueID copy];
  copy->_name = [_name copy];
  copy->_fileURL = [_fileURL copy];
  copy->_mediaType = _mediaType;
  copy->_durationSeconds = _durationSeconds;
  copy->_width = _width;
  copy->_height = _height;
  copy->_framesPerSecond = _framesPerSecond;
  copy->_hasAudio = _hasAudio;
  copy->_audioSampleRate = _audioSampleRate;
  copy->_audioChannels = _audioChannels;
  copy->_thumbnailPath = [_thumbnailPath copy];
  copy->_fileSizeBytes = _fileSizeBytes;
  copy->_creationDate = [_creationDate copy];
  copy->_proxyURL = [_proxyURL copy];
  copy->_metadata = [_metadata copy];
  return copy;
}

- (BOOL)fileExists
{
  if (_fileURL == nil || _fileURL.isFileURL == NO)
    return NO;
  BOOL isFolder = NO;
  return [[NSFileManager defaultManager] fileExistsAtPath: _fileURL.path
                                              isDirectory: &isFolder]
         && !isFolder;
}

- (NSString *)description
{
  return [NSString stringWithFormat:
           @"<VEMediaAsset %@ %@ %ld>",
           _uniqueID, _name, (long)_mediaType];
}

@end
