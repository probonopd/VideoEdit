/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMLTEngine.h"

#import <fftw3.h>
#import <math.h>
#import "VESubtitleFile.h"
#import "VEEffectCatalog.h"
#import "VESubtitle.h"
#import "VETitleRenderer.h"

#import "VEDuckingEffect.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEMLTRuntime.h"
#import "VEProject.h"
#import "VETrack.h"
#import "VEAutoMotionPreset.h"
#import "VEAudioEffect.h"
#import "VESpeedKeyframe.h"
#import "VEProxyManager.h"

#include <framework/mlt.h>
#include <locale.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* Locale-proof number formatting: MLT and libavfilter parse property
 * values expecting a '.' decimal separator, while GNUstep runs under the
 * user's locale where it may be a comma; every numeric string handed to
 * MLT goes through here. */
static NSString *VENum(double value)
{
  char buf[64];
  snprintf(buf, sizeof(buf), "%.6g", value);
  for (char *p = buf; *p; p++)
    if (*p == ',')
      *p = '.';
  return @(buf);
}

/* Fraction encoding for avfilter.eq parameters: its option parser has been
 * observed to reject decimal strings depending on ambient locale state at
 * filter init time, while integer fraction expressions always parse. */
static NSString *VEFraction(double value)
{
  long scaled = lround(value * 1000.0);
  return [NSString stringWithFormat: @"%ld/1000", scaled];
}

static int VEFrameForSeconds(double seconds, double fps)
{
  int f = (int) llround(seconds * fps);
  return f < 0 ? 0 : f;
}

static double VEClamp(double v, double lo, double hi)
{
  if (v < lo)
    return lo;
  if (v > hi)
    return hi;
  return v;
}

@implementation VEMLTEngine
{
  VEProject *_project;

  /* The project was edited since the graph was built. */
  BOOL _graphIsStale;

  /* Owned MLT handles, all recreated per synchronize and released in
   * -destroyGraph; kept explicitly so nothing leaks even when a later
   * build step fails midway. */
  mlt_profile _profile;
  mlt_tractor _tractor;
  /* The SRT the subtitle filter reads; written per graph, removed with
   * it. */
  NSString *_subtitleFilePath;
  NSMutableArray<NSValue *> *_clipProducers;
  NSMutableArray<NSValue *> *_playlists;
  NSMutableArray<NSValue *> *_filters;
  NSMutableArray<NSValue *> *_transitions;
  mlt_producer _backgroundProducer;
  BOOL _destroyingGraph;

  /* Opened media, kept from one graph to the next: every edit rebuilds the
   * graph, and opening each file again made an edit in a long film take
   * seconds. Keyed by service and resource; each clip of a graph takes
   * its own entry, because clips that play at the same moment (a
   * dissolve, the same file on two tracks) would otherwise seek one
   * decoder back and forth. */
  NSMutableDictionary<NSString *, NSMutableArray<NSValue *> *> *_sources;
  NSMutableDictionary<NSString *, NSNumber *> *_sourcesInUse;

  /* Track-indexed rotation animations ("frame=value;...") collected while
   * building rect animations, consumed when planting qtblend. */
  NSMutableDictionary<NSString *, NSString *> *_rotationAnimations;

  double _fps;
  int _width;
  int _height;
  double _durationSeconds;
  NSSize _previewSize;

  /* Title PNGs rendered offscreen live until the next sync/dealloc. */
  NSMutableArray<NSString *> *_tempFiles;

  /* Mapping from clipID to the mlt_producer for that clip, used for
   * in-place filter updates without rebuilding the whole graph. */
  NSMutableDictionary<NSString *, NSValue *> *_clipProducersByID;

  /* Mapping from clipID to array of effect filters (NSValue of mlt_filter)
   * in the same order as VEClip.effects, used for effect parameter updates. */
  NSMutableDictionary<NSString *, NSMutableArray *> *_effectFiltersByClipID;

  /* Mapping from clipID to volume filter for that clip. */
  NSMutableDictionary<NSString *, NSValue *> *_volumeFilterByClipID;

  /* Mapping from clipID to opacity (brightness alpha) filter for that clip. */
  NSMutableDictionary<NSString *, NSValue *> *_opacityFilterByClipID;

  /* Mapping from clipID to fade-in brightness filter for that clip. */
  NSMutableDictionary<NSString *, NSValue *> *_fadeInFilterByClipID;

  /* Mapping from clipID to fade-out brightness filter for that clip. */
  NSMutableDictionary<NSString *, NSValue *> *_fadeOutFilterByClipID;

  /* Mapping from clipID to affine filter for auto-motion (SPEC 22). */
  NSMutableDictionary<NSString *, NSValue *> *_autoMotionFilterByClipID;

  /* Mapping from clipID to ducking volume filter for background clips (SPEC 20). */
  NSMutableDictionary<NSString *, NSValue *> *_duckingFilterByClipID;

  /* Mapping from clipID to array of audio effect filters (NSValue of mlt_filter)
   * in the same order as VEClip.audioEffects, used for audio effect parameter updates. */
  NSMutableDictionary<NSString *, NSMutableArray *> *_audioEffectFiltersByClipID;

  /* Mapping from clipID to affine transform filter for flip/rotation (SPEC 33). */
  NSMutableDictionary<NSString *, NSValue *> *_transformFilterByClipID;

  /* Mapping from clipID to gain filter for audio boost (SPEC 40). */
  NSMutableDictionary<NSString *, NSValue *> *_gainFilterByClipID;

  /* Real audio-out playback runs its own consumer against its own,
   * independent copy of the timeline: MLT's real-time consumer thread
   * pulls frames forward on its own schedule, and letting it seek the
   * SAME tractor the picture polls from would have the two racing to
   * reposition one shared producer from two threads. A whole second
   * VEMLTEngine, synchronized against the same project, keeps them out
   * of each other's way at the cost of one extra graph build per press
   * of Play. */
  VEMLTEngine *_audioEngine;
  mlt_consumer _audioConsumer;

  /* Separate tractor and profile for picture-in-picture preview. */
  mlt_tractor _pipTractor;
  mlt_profile _pipProfile;
  /* The mirror opens every clip of the storyline again, so it is built
   * when the small viewer first asks for a picture of a graph, not on
   * every edit. */
  BOOL _pipStale;
  int _pipTotalFrames;

  /* Pictures made for the viewer by frame number, the one used last at
   * the end of the order; emptied by everything that changes the film or
   * the size of its pictures. */
  NSMutableDictionary<NSNumber *, NSImage *> *_frameCache;
  NSMutableArray<NSNumber *> *_frameCacheOrder;
  NSUInteger _frameCacheBytes;
}

/* About two seconds of full-size preview pictures, many more of the
 * small ones a narrow viewer asks for. */
static const NSUInteger kVEFrameCacheByteLimit = 96 * 1024 * 1024;

- (instancetype)init
{
  self = [super init];
  if (self)
    {
      _clipProducers = [[NSMutableArray alloc] init];
      _sources = [[NSMutableDictionary alloc] init];
      _frameCache = [[NSMutableDictionary alloc] init];
      _frameCacheOrder = [[NSMutableArray alloc] init];
      _sourcesInUse = [[NSMutableDictionary alloc] init];
      _playlists = [[NSMutableArray alloc] init];
      _filters = [[NSMutableArray alloc] init];
      _transitions = [[NSMutableArray alloc] init];
      _rotationAnimations = [[NSMutableDictionary alloc] init];
      _tempFiles = [[NSMutableArray alloc] init];
      _clipProducersByID = [[NSMutableDictionary alloc] init];
      _effectFiltersByClipID = [[NSMutableDictionary alloc] init];
      _volumeFilterByClipID = [[NSMutableDictionary alloc] init];
      _opacityFilterByClipID = [[NSMutableDictionary alloc] init];
      _fadeInFilterByClipID = [[NSMutableDictionary alloc] init];
      _fadeOutFilterByClipID = [[NSMutableDictionary alloc] init];
      _autoMotionFilterByClipID = [[NSMutableDictionary alloc] init];
      _duckingFilterByClipID = [[NSMutableDictionary alloc] init];
      _audioEffectFiltersByClipID = [[NSMutableDictionary alloc] init];
      _transformFilterByClipID = [[NSMutableDictionary alloc] init];
      _gainFilterByClipID = [[NSMutableDictionary alloc] init];
      _pipTractor = NULL;
      _pipProfile = NULL;
      _destroyingGraph = NO;
      _previewSize = NSMakeSize(320, 240);
      VEMLTEnsureRuntime();
    }
  return self;
}

- (void)dealloc
{
  [self stopAudioPlayback];
  [_audioEngine release];
  [self removeSubtitleFile];
  [self destroyGraph];
  [self closeSourcesBeyondUse];
  [_sources release];
  [_sourcesInUse release];
  [_frameCache release];
  [_frameCacheOrder release];
  for (NSString *path in _tempFiles)
    [[NSFileManager defaultManager] removeItemAtPath: path error: nil];
  [_project release];
  [super dealloc];
}

#pragma mark - Graph ownership

- (void)destroyGraph
{
  if (_destroyingGraph)
    return;
  _destroyingGraph = YES;

  /* Close tractor first - this releases multitrack/field and everything
   * attached to them (including transitions and filters that are also in
   * our arrays). After this, we must NOT close transitions/filters again. */
  if (_tractor)
    {
      mlt_tractor_close(_tractor);
      _tractor = NULL;
    }
  if (_backgroundProducer)
    {
      mlt_producer_close(_backgroundProducer);
      _backgroundProducer = NULL;
    }
  if (_pipTractor)
    {
      mlt_tractor_close(_pipTractor);
      _pipTractor = NULL;
    }
  /* Do NOT close _pipProfile here - it shares internal data with _profile
   * via memcpy, so closing it would corrupt _profile. The PiP tractor
   * doesn't own the profile, and the next buildPiPTractorForProject will
   * create a fresh profile anyway. */
  _pipProfile = NULL;
  _pipStale = NO;
  [self invalidateFrameCache];
  /* Playlists and clip producers are NOT attached to tractor and must be
   * closed separately. Transitions and filters WERE attached to tractor's
   * field and are now invalid after tractor_close - just clear the arrays. */
  [self disconnectSourcesFromGraph];
  for (NSValue *boxed in _playlists)
    {
      mlt_playlist p;
      [boxed getValue: &p];
      if (p)
        mlt_playlist_close(p);
    }
  [_playlists removeAllObjects];
  for (NSValue *boxed in _clipProducers)
    {
      mlt_producer p;
      [boxed getValue: &p];
      if (p)
        mlt_producer_close(p);
    }
  [_clipProducers removeAllObjects];
  [_sourcesInUse removeAllObjects];
  /* Transitions and filters were attached to tractor's field and are now
   * invalid - just clear the arrays without closing (avoids double-close) */
  [_transitions removeAllObjects];
  [_filters removeAllObjects];
  [_rotationAnimations removeAllObjects];
  [_clipProducersByID removeAllObjects];
  [_effectFiltersByClipID removeAllObjects];
  [_volumeFilterByClipID removeAllObjects];
  [_opacityFilterByClipID removeAllObjects];
  [_fadeInFilterByClipID removeAllObjects];
  [_fadeOutFilterByClipID removeAllObjects];
  [_autoMotionFilterByClipID removeAllObjects];
  [_duckingFilterByClipID removeAllObjects];
  [_audioEffectFiltersByClipID removeAllObjects];
  [_transformFilterByClipID removeAllObjects];
  [_gainFilterByClipID removeAllObjects];
  _durationSeconds = 0.0;
  _destroyingGraph = NO;
}

- (void)clearTempFiles
{
  NSFileManager *fm = [NSFileManager defaultManager];
  for (NSString *path in _tempFiles)
    [fm removeItemAtPath: path error: nil];
  [_tempFiles removeAllObjects];
}

#pragma mark - Profile

- (BOOL)ensureProfileWithSettings:(VEProjectSettings *)settings
                            error:(NSError **)error
{
  if (settings.fps <= 0.0 || settings.width <= 0 || settings.height <= 0)
    {
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorBadSettings
                          userInfo:
                            @{ NSLocalizedDescriptionKey:
                                 _(@"Project fps and resolution must be "
                                   @"positive.") }];
      return NO;
    }

  BOOL matches = NO;
  if (_profile)
    {
      double currentFPS = (double) _profile->frame_rate_num /
                          (double) _profile->frame_rate_den;
      matches = fabs(currentFPS - settings.fps) < 1e-9 &&
                _profile->width == settings.width &&
                _profile->height == settings.height;
    }
  if (matches)
    return YES; /* _fps/_width/_height were set when _profile was built */

  /* Opened media belongs to the profile it was opened for. */
  [self destroyGraph];
  [self closeSourcesBeyondUse];
  if (_profile)
    {
      mlt_profile_close(_profile);
      _profile = NULL;
    }
  _profile = mlt_profile_init(NULL);
  if (!_profile)
    {
      if (error)
        *error = [NSError errorWithDomain: VEMediaEngineErrorDomain
                                     code:
                                       VEMediaEngineErrorServiceUnavailable
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"The media engine could not start.") }];
      return NO;
    }
  memset(_profile, 0, sizeof(*_profile));
  _profile->description = strdup("VideoEdit");
  int num = (int) llround(settings.fps * 1000.0);
  int den = 1000;
  while (num % 2 == 0 && den % 2 == 0 && num > 0)
    {
      num /= 2;
      den /= 2;
    }
  _profile->frame_rate_num = num;
  _profile->frame_rate_den = den;
  _profile->width = settings.width;
  _profile->height = settings.height;
  _profile->progressive = 1;
  _profile->sample_aspect_num = 1;
  _profile->sample_aspect_den = 1;
  _profile->display_aspect_num = settings.width;
  _profile->display_aspect_den = settings.height;
  _profile->colorspace = 709;
  _fps = (double) num / (double) den;
  _width = settings.width;
  _height = settings.height;
  return YES;
}

#pragma mark - Title rendering

/* Offscreen drawing initializes the GUI backend on first use; without an
 * application instance the backend cannot set up and drawing hangs or
 * raises, so make sure one exists before rendering titles. */
- (BOOL)canRenderTitles:(NSError **)error
{
  if ([NSThread isMainThread] == NO)
    {
      if (error)
        *error = [NSError errorWithDomain: VEMediaEngineErrorDomain
                                     code: VEMediaEngineErrorRenderFailed
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"Titles can only be rendered on the main thread.")
                      }];
      return NO;
    }
  if (NSApp == nil)
    [NSApplication sharedApplication];
  return YES;
}

/* Renders a title payload into a transparent PNG sized to the profile so
 * qtblend can composite it full-frame (PLAN decision 6). */
- (NSString *)renderTitlePNG:(NSDictionary *)payload error:(NSError **)error
{
  if (![self canRenderTitles: error])
    return nil;

  NSImage *canvas = [VETitleRenderer imageForTitlePayload: payload
                                                frameSize: NSMakeSize(_width, _height)];
  NSBitmapImageRep *rep =
    [NSBitmapImageRep imageRepWithData: [canvas TIFFRepresentation]];
  if (!rep)
    {
      if (error)
        *error = [NSError errorWithDomain: VEMediaEngineErrorDomain
                                     code: VEMediaEngineErrorRenderFailed
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"The title graphic could not be rendered.") }];
      return nil;
    }

  NSData *png = [rep representationUsingType: NSPNGFileType properties: @{}];
  if (!png || png.length == 0)
    {
      if (error)
        *error = [NSError errorWithDomain: VEMediaEngineErrorDomain
                                     code: VEMediaEngineErrorRenderFailed
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"The title graphic could not be rendered.") }];
      return nil;
    }
  NSString *dir =
    [NSTemporaryDirectory() stringByAppendingPathComponent:
           [NSString stringWithFormat: @"VideoEdit-titles-%ld",
                 (long) getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir
                            withIntermediateDirectories: YES
                                                 attributes: nil
                                                      error: nil];
  NSString *path =
    [dir stringByAppendingPathComponent:
           [NSString stringWithFormat: @"title-%@.png",
                 [NSUUID UUID].UUIDString]];
  if (![png writeToFile: path atomically: YES])
    {
      if (error)
        *error = [NSError errorWithDomain: VEMediaEngineErrorDomain
                                     code: VEMediaEngineErrorRenderFailed
                                 userInfo:
                    @{ NSLocalizedDescriptionKey:
                         _(@"The title graphic could not be written.") }];
      return nil;
    }
  [_tempFiles addObject: path];
  return path;
}

#pragma mark - Opened media

/* A cut of opened media for one clip: its own range and filters over a
 * decoder that no other clip of this graph uses. */
- (mlt_producer)newCutOfService:(NSString *)service
                       resource:(NSString *)resource
{
  return [self newCutOfService: service resource: resource properties: nil];
}

/* Properties that change what the media produces (the frame a hold
 * repeats) are set on the opened media, so media opened with other ones
 * is other media. */
- (mlt_producer)newCutOfService:(NSString *)service
                       resource:(NSString *)resource
                     properties:(NSDictionary<NSString *, NSNumber *> *)properties
{
  NSMutableString *key = [NSMutableString stringWithFormat: @"%@|%@",
                                          service ?: @"", resource];
  for (NSString *name in [[properties allKeys]
                           sortedArrayUsingSelector: @selector(compare:)])
    [key appendFormat: @"|%@=%@", name, properties[name]];
  NSMutableArray<NSValue *> *opened = _sources[key];
  if (opened == nil)
    {
      opened = [NSMutableArray array];
      _sources[key] = opened;
    }
  NSUInteger used = [_sourcesInUse[key] unsignedIntegerValue];
  if (used == [opened count])
    {
      mlt_producer source =
        mlt_factory_producer(_profile,
                             service ? service.UTF8String : NULL,
                             resource.fileSystemRepresentation);
      if (source == NULL)
        return NULL;
      for (NSString *name in properties)
        mlt_properties_set_int(MLT_PRODUCER_PROPERTIES(source),
                               name.UTF8String,
                               [properties[name] intValue]);
      [opened addObject: [NSValue valueWithPointer: source]];
    }
  _sourcesInUse[key] = @(used + 1);

  mlt_producer source;
  [opened[used] getValue: &source];
  return mlt_producer_cut(source, 0, mlt_producer_get_length(source) - 1);
}

/* A playlist listens to the media its clips are cut from and does not
 * stop when it is closed; the next graph's filters on the same media
 * would then call into the closed one. */
- (void)disconnectSourcesFromGraph
{
  for (NSMutableArray<NSValue *> *opened in [_sources allValues])
    for (NSValue *boxedSource in opened)
      {
        mlt_producer source;
        [boxedSource getValue: &source];
        mlt_properties sp = MLT_PRODUCER_PROPERTIES(source);
        for (NSValue *boxed in _playlists)
          mlt_events_disconnect(sp, [boxed pointerValue]);
      }
}

/* Media the last graph did not need any more is closed, so a file taken
 * out of the film is not held open for as long as the project is. */
- (void)closeSourcesBeyondUse
{
  for (NSString *key in [_sources allKeys])
    {
      NSMutableArray<NSValue *> *opened = _sources[key];
      NSUInteger used = [_sourcesInUse[key] unsignedIntegerValue];
      while ([opened count] > used)
        {
          mlt_producer source;
          [[opened lastObject] getValue: &source];
          mlt_producer_close(source);
          [opened removeLastObject];
        }
      if (used == 0)
        [_sources removeObjectForKey: key];
    }
}

#pragma mark - Clip producers

/* Builds one producer per clip instance (producers are never shared across
 * clips or threads), maps source range through speed, attaches clip-local
 * filters, then narrows the playable range. */
- (mlt_producer)producerForClip:(VEClip *)clip
                       inProject:(VEProject *)project
                           error:(NSError **)error
{
  NSString *service = nil;
  NSString *resource = nil;
  /* A freeze frame repeats one picture; speed and direction mean nothing
   * to it. */
  BOOL frozen = clip.isFrozen && !clip.isTitleClip;
  BOOL hasSpeedKeyframes = !frozen && [clip.speedKeyframes count] > 0;
  double speed = (hasSpeedKeyframes || frozen) ? 1.0
    : (fabs(clip.speed - 1.0) > 1e-9 ? clip.speed : 1.0);
  /* Backwards playback is a negative timewarp speed. */
  BOOL reversed = !hasSpeedKeyframes && !frozen && clip.isReversed
                  && !clip.isTitleClip;

  if (clip.isTitleClip)
    {
      NSString *png = [self renderTitlePNG: clip.titlePayload error: error];
      if (!png)
        return NULL;
      service = @"qimage";
      resource = png;
    }
  else
    {
      VEMediaAsset *asset = [project assetWithID: clip.assetID];
      if (!asset)
        {
          if (error)
            *error = [NSError errorWithDomain: VEMediaEngineErrorDomain
                                         code:
                                           VEMediaEngineErrorUnknownAsset
                                     userInfo:
                                @{ NSLocalizedDescriptionKey:
                                     [NSString stringWithFormat:
                                                   _(@"Clip %@ references "
                                                     @"unknown asset %@"),
                                                   clip.uniqueID,
                                                   clip.assetID] }];
          return NULL;
        }
      if (_useProxies)
        {
          NSString *proxyPath = [[VEProxyManager sharedManager] proxyPathForAsset: asset];
          if (proxyPath != nil)
            resource = proxyPath;
          else
            resource = asset.fileURL.path;
        }
      else
        {
          resource = asset.fileURL.path;
        }
      /* Use timewarp only when no speed keyframes and speed is not 1.0 */
      if (frozen)
        service = @"hold";
      else if (!hasSpeedKeyframes && (speed != 1.0 || reversed))
        service = @"timewarp";
    }

  int lengthFrames = VEFrameForSeconds(clip.timelineDuration, _fps);
  if (lengthFrames < 1)
    lengthFrames = 1;

  mlt_producer producer = NULL;
  if (clip.isTitleClip)
    {
      /* A title's picture is drawn anew for every graph, so there is
       * nothing to keep. */
      producer = mlt_factory_producer(_profile,
                                      service.fileSystemRepresentation,
                                      resource.fileSystemRepresentation);
      if (!producer)
        producer = mlt_factory_producer(_profile, "pixbuf",
                                        resource.fileSystemRepresentation);
    }
  else if ([service isEqualToString: @"timewarp"])
    {
      /* timewarp resource syntax is "[speed:]resource"; a negative speed
       * plays the source backwards. It is opened through the loader like
       * any other media: what fits the picture into the frame and brings
       * the sound to the film's sample rate is added there, and warped
       * media needs both as much as any other. */
      NSString *warpResource =
        [NSString stringWithFormat: @"%@:%@:%@", service,
                  VENum(reversed ? -speed : speed), resource];
      producer = [self newCutOfService: nil
                              resource: warpResource
                            properties: @{
                              @"warp_pitch": @(clip.keepsPitch ? 1 : 0) }];
    }
  else if (frozen)
    producer = [self newCutOfService: service
                            resource: resource
                          properties: @{
                            @"frame": @(VEFrameForSeconds(clip.sourceIn, _fps)),
                            @"length": @(lengthFrames),
                            @"out": @(lengthFrames - 1) }];
  else
    producer = [self newCutOfService: service resource: resource];

  if (!producer)
    {
      NSLog(@"DEBUG producerForClip: FAILED service=%@ resource=%@ clipID=%@", service, resource, clip.uniqueID);
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorServiceUnavailable
                          userInfo:
                            @{ NSLocalizedDescriptionKey:
                                 [NSString stringWithFormat:
                                               _(@"Media service %@ could "
                                                 @"not open %@"),
                                               service ?: @"loader",
                                               resource] }];
      return NULL;
    }

  /* Filters attach before the range is narrowed so their own ranges stay
   * "follow the producer"; every animated value is expressed in producer
   * frames and therefore needs the clip's in-point as offset. */
  /* timewarp position p shows source time p*speed/fps, so the clip start
   * sits sourceIn/speed seconds into the warped stream. */
  int inFrame;
  if (frozen)
    inFrame = 0;
  else if (reversed)
    /* The reversed stream starts at the end of the source, so the out
     * point is found by counting back from the stream's own length. */
    inFrame = MAX(0, mlt_producer_get_length(producer)
                     - VEFrameForSeconds(clip.sourceOut / speed, _fps));
  else
    inFrame = VEFrameForSeconds(clip.sourceIn / speed, _fps);
  [self attachFiltersToProducer: producer
                         forClip: clip
                       inProject: project
                        inFrame: inFrame
                   lengthFrames: lengthFrames];
  mlt_producer_set_in_and_out(producer, inFrame,
                              inFrame + lengthFrames - 1);

  [_clipProducers addObject: [NSValue valueWithPointer: producer]];
  _clipProducersByID[clip.uniqueID] = [NSValue valueWithPointer: producer];
  return producer;
}

#pragma mark - Filters

/* Builds an MLT animation string for the volume of a background clip,
 * accounting for all foreground clips that have ducking enabled.
 * Returns nil if no ducking applies to this background clip.
 * The animation string uses frame numbers relative to the producer's
 * frame 0 (i.e., relative to the background clip's timelineStart). */
- (NSString *)duckingVolumeAnimationForBackgroundClip:(VEClip *)bgClip
                                          inProject:(VEProject *)project
{
  double bgStart = bgClip.timelineStart;
  double bgEnd = bgClip.timelineEnd;

  NSMutableArray<NSNumber *> *boundaryTimes = [NSMutableArray array];
  NSMutableDictionary<NSNumber *, NSNumber *> *levelAtTime = [NSMutableDictionary dictionary];
  [boundaryTimes addObject: @(bgStart)];
  [boundaryTimes addObject: @(bgEnd)];
  levelAtTime[@(bgStart)] = @(1.0);
  levelAtTime[@(bgEnd)] = @(1.0);

  for (VETrack *track in project.timeline.tracks)
    {
      for (VEClip *fgClip in track.clips)
        {
          if (fgClip.duckingEffect == nil || !fgClip.duckingEffect.isEnabled)
            continue;

          double fgStart = fgClip.timelineStart;
          double fgEnd = fgClip.timelineEnd;

          double overlapStart = MAX(bgStart, fgStart);
          double overlapEnd = MIN(bgEnd, fgEnd);
          if (overlapEnd <= overlapStart)
            continue;

          double transDur = fgClip.duckingEffect.transitionDuration;
          double reduction = fgClip.duckingEffect.reduction;
          double duckedLevel = 1.0 - reduction;
          if (duckedLevel < 0.01)
            duckedLevel = 0.01;

          double fadeInStart = overlapStart;
          double fadeInEnd = MIN(overlapStart + transDur, overlapEnd);
          double fadeOutStart = MAX(overlapEnd - transDur, overlapStart);
          double fadeOutEnd = overlapEnd;

          NSArray *existingTimes = [boundaryTimes copy];
          for (NSNumber *t in existingTimes)
            {
              double tv = t.doubleValue;
              if (tv > fadeInStart && tv < fadeInEnd)
                {
                  [boundaryTimes addObject: @(fadeInStart)];
                  [boundaryTimes addObject: @(fadeInEnd)];
                }
              if (tv > fadeOutStart && tv < fadeOutEnd)
                {
                  [boundaryTimes addObject: @(fadeOutStart)];
                  [boundaryTimes addObject: @(fadeOutEnd)];
                }
            }
          [boundaryTimes addObject: @(fadeInStart)];
          [boundaryTimes addObject: @(fadeInEnd)];
          [boundaryTimes addObject: @(fadeOutStart)];
          [boundaryTimes addObject: @(fadeOutEnd)];

          double currentLevel = [levelAtTime[@(fadeInStart)] doubleValue];
          double newLevel = currentLevel * duckedLevel;
          levelAtTime[@(fadeInStart)] = @(currentLevel);
          levelAtTime[@(fadeInEnd)] = @(newLevel);
          levelAtTime[@(fadeOutStart)] = @(newLevel);
          levelAtTime[@(fadeOutEnd)] = @(currentLevel);
        }
    }

  if ([boundaryTimes count] <= 2)
    return nil;

  [boundaryTimes sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
    return [a compare: b];
  }];

  NSMutableString *anim = [NSMutableString string];
  double prevLevel = 1.0;
  for (NSUInteger i = 0; i < [boundaryTimes count]; i++)
    {
      double t = [boundaryTimes[i] doubleValue];
      double frame = (t - bgStart) * _fps;
      if (frame < 0)
        frame = 0;
      double level = [levelAtTime[@(t)] doubleValue];
      if (fabs(level - prevLevel) > 1e-9 || i == 0)
        {
          if (anim.length > 0)
            [anim appendString: @";"];
          [anim appendFormat: @"%@=%@", VENum(frame), VENum(level)];
          prevLevel = level;
        }
    }

  return anim.length > 0 ? anim : nil;
}

/* Encodes a VEKeyframes track (seconds relative to clip start) as an MLT
 * animation string like "0=1.0;25=0.5"; constant fallback otherwise.
 * Frames are expressed in producer time, so clip-local key times shift by
 * the clip's source-in frame. */
- (NSString *)animationStringForKeyframes:(VEKeyframes *)keyframes
                             defaultValue:(double)defaultValue
                              clipSeconds:(double)clipSeconds
                             offsetFrames:(int)offsetFrames
{
  NSArray<NSNumber *> *times = keyframes.keyTimes;
  if (times.count == 0)
    return VENum(defaultValue);
  NSMutableString *s = [NSMutableString string];
  for (NSUInteger i = 0; i < times.count; i++)
    {
      double t = times[i].doubleValue;
      if (i > 0)
        [s appendString: @";"];
      /* MLT reads the character before "=" as how the value travels to
       * the next key: nothing is a straight line, "c" eases in and out
       * (the curve the model computes too) and "|" holds. */
      NSString *type = @"";
      switch ([keyframes styleAtTime: t])
        {
          case VEKeyframeStyleSmooth: type = @"c"; break;
          case VEKeyframeStyleHold: type = @"|"; break;
          case VEKeyframeStyleLinear: break;
        }
      [s appendFormat: @"%@%@=%@",
            VENum((double) (offsetFrames + VEFrameForSeconds(t, _fps))),
            type,
            VENum([keyframes valueAtTime: t])];
    }
  /* Hold the last key until the clip ends so the tail never reverts. */
  double lastTime = times.lastObject.doubleValue;
  int endFrame = offsetFrames + VEFrameForSeconds(clipSeconds, _fps);
  if (lastTime < clipSeconds - 1e-9)
    [s appendFormat: @";%@=%@", VENum((double) endFrame),
          VENum([keyframes valueAtTime: lastTime])];
  return s;
}

- (void)attachFiltersToProducer:(mlt_producer)producer
                           forClip:(VEClip *)clip
                         inProject:(VEProject *)project
                          inFrame:(int)inFrame
                     lengthFrames:(int)lengthFrames
{
  /* --- speed ramping (SPEC 18): avfilter.video.speed with animation --- */
  if ([clip.speedKeyframes count] > 0 && !clip.isFrozen)
    {
      mlt_filter speedFilter = mlt_factory_filter(_profile, "avfilter.video.speed", NULL);
      if (speedFilter)
        {
          mlt_properties sp = mlt_filter_properties(speedFilter);
          NSMutableString *speedAnim = [NSMutableString string];
          for (VESpeedKeyframe *skf in clip.speedKeyframes)
            {
              if (speedAnim.length > 0)
                [speedAnim appendString: @";"];
              double frame = (double) (inFrame + VEFrameForSeconds(skf.time, _fps));
              [speedAnim appendFormat: @"%@=%@", VENum(frame), VENum(skf.speed)];
            }
          /* Hold last speed until clip ends */
          if (clip.speedKeyframes.count > 0)
            {
              VESpeedKeyframe *lastKf = clip.speedKeyframes.lastObject;
              int endFrame = inFrame + lengthFrames - 1;
              if (lastKf.time < clip.timelineDuration - 1e-9)
                [speedAnim appendFormat: @";%@=%@", VENum((double) endFrame), VENum(lastKf.speed)];
            }
          mlt_properties_set(sp, "speed", [speedAnim UTF8String]);
          mlt_service_attach((mlt_service) producer, speedFilter);
          [_filters addObject: [NSValue valueWithPointer: speedFilter]];
        }
      else
        NSLog(@"[VEMediaEngine] WARNING: MLT filter 'avfilter.video.speed' "
              @"unavailable; speed ramping skipped for clip %@",
              clip.uniqueID);
    }

  /* --- video stabilization (deshake filter) --- */
  if (clip.stabilizationEnabled && !clip.isTitleClip)
    {
      mlt_filter stabFilter = mlt_factory_filter(_profile, "deshake", NULL);
      if (stabFilter)
        {
          mlt_service_attach((mlt_service) producer, stabFilter);
          [_filters addObject: [NSValue valueWithPointer: stabFilter]];
        }
      else
        NSLog(@"[VEMediaEngine] WARNING: MLT filter 'deshake' "
              @"unavailable; video stabilization skipped for clip %@",
              clip.uniqueID);
    }

  /* --- audio level (SPEC 19): volume/mute/keyframes --- */
  VEMediaAsset *asset =
    clip.isTitleClip ? nil : [project assetWithID: clip.assetID];
  BOOL audioRelevant =
    (asset && asset.hasAudio) || !clip.volumeKeyframes.isEmpty;

  /* --- audio gain (SPEC 40): boost/reduce before volume --- */
  if (audioRelevant && clip.audioGain != 1.0)
    {
      mlt_filter gain = mlt_factory_filter(_profile, "volume", NULL);
      if (gain)
        {
          mlt_properties gp = mlt_filter_properties(gain);
          mlt_properties_set(gp, "gain", [VENum(clip.audioGain) UTF8String]);
          mlt_service_attach((mlt_service) producer, gain);
          [_filters addObject: [NSValue valueWithPointer: gain]];
          _gainFilterByClipID[clip.uniqueID] =
            [NSValue valueWithPointer: gain];
        }
    }

  if (audioRelevant)
    {
      double baseVolume = clip.muted ? 0.0 : clip.volume;
      mlt_filter volume = mlt_factory_filter(_profile, "volume", NULL);
      if (volume)
        {
          mlt_properties vp = mlt_filter_properties(volume);
          mlt_properties_set(vp, "level",
              [[self animationStringForKeyframes: clip.volumeKeyframes
                                    defaultValue: baseVolume
                                     clipSeconds: clip.timelineDuration
                                    offsetFrames: inFrame]
                UTF8String]);
          mlt_service_attach((mlt_service) producer, volume);
          [_filters addObject: [NSValue valueWithPointer: volume]];
          _volumeFilterByClipID[clip.uniqueID] =
            [NSValue valueWithPointer: volume];
        }
      else
        NSLog(@"[VEMediaEngine] WARNING: MLT filter 'volume' unavailable; "
              @"clip %@ plays at full level",
              clip.uniqueID);
    }

  /* --- audio effects (SPEC 19): EQ, Compressor, Reverb, Noise Reduction --- */
  for (NSUInteger i = 0; i < [clip.audioEffects count]; i++)
    {
      VEAudioEffect *audioEffect = clip.audioEffects[i];
      [self applyAudioEffect: audioEffect
                   atIndex: i
            onClipWithID: clip.uniqueID
               toProducer: producer];
    }

  /* --- clip opacity: the brightness filter's alpha, a constant or an
   * animation for keyframes and fades (MLT has no plain alpha filter) --- */
  BOOL needsOpacityFades = (clip.opacityFadeInDuration > 0.0 || clip.opacityFadeOutDuration > 0.0);
  if (clip.opacity < 0.999 || !clip.opacityKeyframes.isEmpty || needsOpacityFades)
    {
      mlt_filter opacityFilter = [self newOpacityFilterForClip: clip
                                                       inFrame: inFrame
                                                  lengthFrames: lengthFrames];
      if (opacityFilter)
        {
          mlt_service_attach((mlt_service) producer, opacityFilter);
          [_filters addObject: [NSValue valueWithPointer: opacityFilter]];
          _opacityFilterByClipID[clip.uniqueID] =
            [NSValue valueWithPointer: opacityFilter];
        }
    }

  /* --- clip-level audio/video fades (independent of transitions) --- */
  if (clip.fadeInSeconds > 0.0 || clip.fadeOutSeconds > 0.0)
    [self attachClipFadesToProducer: producer
                            forClip: clip
                             inFrame: inFrame
                        lengthFrames: lengthFrames];

  /* --- curated effects (SPEC 17) --- */
  for (NSUInteger i = 0; i < [clip.effects count]; i++)
    {
      VEEffect *effect = clip.effects[i];
      [self applyEffect: effect
                atIndex: i
         onClipWithID: clip.uniqueID
            toProducer: producer];
    }

  /* --- audio ducking (SPEC 20): reduce volume on background clips during
   * foreground clip's active range. The ducking effect lives on the
   * foreground clip; this block handles the volume reduction on other clips. */
  if (audioRelevant && clip.duckingEffect == nil)
    {
      NSString *duckingAnim =
        [self duckingVolumeAnimationForBackgroundClip:clip inProject:project];
      if (duckingAnim != nil)
        {
          mlt_filter duckVol = mlt_factory_filter(_profile, "volume", NULL);
          if (duckVol)
            {
              mlt_properties vp = mlt_filter_properties(duckVol);
              mlt_properties_set(vp, "level", [duckingAnim UTF8String]);
              mlt_service_attach((mlt_service) producer, duckVol);
              [_filters addObject: [NSValue valueWithPointer: duckVol]];
              _duckingFilterByClipID[clip.uniqueID] =
                [NSValue valueWithPointer: duckVol];
            }
        }
    }

  /* --- clip transform: flip and rotation (SPEC 33) --- */
  if (clip.flipHorizontal || clip.flipVertical || clip.rotationDegrees != 0.0)
    {
      [self applyTransformToProducer: producer forClip: clip];
    }
}

- (void)applyEffect:(VEEffect *)effect
            atIndex:(NSUInteger)index
     onClipWithID:(NSString *)clipID
        toProducer:(mlt_producer)producer
{
  NSString *eid = effect.effectID;
  mlt_filter filter = NULL;
  const char *filterService = NULL;
  const char *paramName = NULL;
  NSString *paramValue = nil;

  if ([eid isEqualToString: @"brightness"])
    {
      filterService = "brightness";
      paramName = "level";
      paramValue = VENum([effect valueForParameterNamed: @"level"]);
    }
  else if ([eid isEqualToString: @"contrast"] ||
           [eid isEqualToString: @"saturation"])
    {
      filterService = "avfilter.eq";
      paramName =
        [eid isEqualToString: @"contrast"] ? "av.contrast" : "av.saturation";
      paramValue = VEFraction([effect valueForParameterNamed: @"level"]);
    }
  else if ([eid isEqualToString: @"mask"])
    {
      filter = mlt_factory_filter(_profile, "frei0r.alphaspot", NULL);
      if (filter)
        {
          [self applyMask: effect toFilter: filter];
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _effectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _effectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }
  else if ([eid isEqualToString: @"lut"])
    {
      /* A lookup table is a file, and without one there is nothing to
       * apply; the clip is left as it is rather than guessed at. */
      if ([effect.filePath length] == 0)
        {
          NSLog(@"[VEMediaEngine] WARNING: a lookup table effect without "
                @"a file is skipped");
          return;
        }
      filter = mlt_factory_filter(_profile, "avfilter.lut3d", NULL);
      if (filter)
        {
          mlt_properties_set(mlt_filter_properties(filter), "av.file",
                             [effect.filePath UTF8String]);
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _effectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _effectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }
  else if ([eid isEqualToString: @"grade"])
    {
      filter = mlt_factory_filter(_profile, "lift_gamma_gain", NULL);
      if (filter)
        {
          [self applyGrade: effect toFilter: filter];
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _effectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _effectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }
  else if ([eid isEqualToString: @"temperature"])
    {
      filterService = "avfilter.colortemperature";
      paramName = "av.temperature";
      paramValue = VENum([effect valueForParameterNamed: @"kelvin"]);
    }
  else if ([eid isEqualToString: @"exposure"])
    {
      filterService = "avfilter.exposure";
      paramName = "av.exposure";
      paramValue = VENum([effect valueForParameterNamed: @"stops"]);
    }
  else if ([eid isEqualToString: @"blur"])
    {
      filter = mlt_factory_filter(_profile, "box_blur", NULL);
      if (filter)
        {
          /* box_blur radii are percent of frame size where 100% equals a
           * blur radius of 10% of the width; convert requested pixels. */
          double radiusPx = [effect valueForParameterNamed: @"radius"];
          double percent =
            _width > 0 ? radiusPx * 1000.0 / (double) _width : 0.0;
          mlt_properties fp = mlt_filter_properties(filter);
          mlt_properties_set(fp, "hradius", VENum(percent).UTF8String);
          mlt_properties_set(fp, "vradius", VENum(percent).UTF8String);
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _effectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _effectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }
  else if ([eid isEqualToString: @"crop"])
    {
      filter = mlt_factory_filter(_profile, "crop", NULL);
      if (filter)
        {
          mlt_properties fp = mlt_filter_properties(filter);
          mlt_properties_set_int(
            fp, "left",
            (int) ([effect valueForParameterNamed: @"left"] * _width / 100.0));
          mlt_properties_set_int(
            fp, "right",
            (int) ([effect valueForParameterNamed: @"right"] * _width /
                   100.0));
          mlt_properties_set_int(
            fp, "top",
            (int) ([effect valueForParameterNamed: @"top"] * _height / 100.0));
          mlt_properties_set_int(
            fp, "bottom",
            (int) ([effect valueForParameterNamed: @"bottom"] * _height /
                   100.0));
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _effectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _effectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }
  else if ([eid isEqualToString: @"resize"])
    {
      /* Scale to the requested size around the frame center via the
       * qtblend filter's rect (the only reliable scaler in this module
       * set that composites correctly with our tractor stack). */
      double tw = MAX([effect valueForParameterNamed: @"width"], 16.0);
      double th = MAX([effect valueForParameterNamed: @"height"], 16.0);
      double x = (_width - tw) / 2.0;
      double y = (_height - th) / 2.0;
      filter = mlt_factory_filter(_profile, "qtblend", NULL);
      if (filter)
        {
          mlt_properties fp = mlt_filter_properties(filter);
          NSString *rect =
            [NSString stringWithFormat: @"0=%@ %@ %@x%@ 100", VENum(x),
                  VENum(y), VENum(tw), VENum(th)];
          mlt_properties_set(fp, "rect", rect.UTF8String);
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _effectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _effectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }
  else if ([eid isEqualToString: @"opacity"])
    {
      filterService = "brightness";
      paramName = "alpha";
      paramValue = VENum([effect valueForParameterNamed: @"opacity"]);
    }
  else if ([VEEffectCatalog definitionForEffectID: eid].service != nil)
    {
      /* An effect from a plugin names its MLT filter and where each of
       * its numbers goes, so it needs nothing from the engine. */
      VEEffectDefinition *definition =
        [VEEffectCatalog definitionForEffectID: eid];
      filter = mlt_factory_filter(_profile,
                                  [definition.service UTF8String], NULL);
      if (filter)
        {
          [self applyPluginEffect: effect
                       definition: definition
                         toFilter: filter];
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _effectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _effectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }
  else
    {
      /* Unknown effect IDs are skipped loudly instead of guessed at. */
      NSLog(@"[VEMediaEngine] WARNING: skipping unknown effect id '%@'", eid);
      return;
    }

  if (!filter && filterService && paramName && paramValue)
    {
      filter = mlt_factory_filter(_profile, filterService, NULL);
      if (filter)
        {
          mlt_properties_set(mlt_filter_properties(filter), paramName,
                             paramValue.UTF8String);
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _effectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _effectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }

  if (!filter)
    NSLog(@"[VEMediaEngine] WARNING: MLT service for effect '%@' "
          @"unavailable; effect skipped",
          eid);
}

/* What the whole track does to its sound: one gain and one place
 * between the speakers for everything on it, on top of what each clip
 * says for itself. Nothing is attached while the track is neutral, so a
 * project that never touched the mixer builds the same graph as before. */
- (void)applyMixForTrack:(VETrack *)track toPlaylist:(mlt_playlist)playlist
{
  mlt_producer producer = mlt_playlist_producer(playlist);
  if (producer == NULL)
    return;

  if (fabs(track.gain - 1.0) > 1e-9)
    {
      mlt_filter gain = mlt_factory_filter(_profile, "volume", NULL);
      if (gain)
        {
          mlt_properties_set(mlt_filter_properties(gain), "gain",
                             [VENum(track.gain) UTF8String]);
          mlt_service_attach((mlt_service) producer, gain);
          [_filters addObject: [NSValue valueWithPointer: gain]];
        }
    }

  if (fabs(track.pan) > 1e-9)
    {
      mlt_filter pan = mlt_factory_filter(_profile, "panner", NULL);
      if (pan)
        {
          /* The panner counts from the left speaker at 0 to the right
           * at 1, while a track says -1 left, 0 middle, 1 right. */
          mlt_properties properties = mlt_filter_properties(pan);
          mlt_properties_set_int(properties, "channel", -1);
          mlt_properties_set(properties, "split",
            [VENum((track.pan + 1.0) / 2.0) UTF8String]);
          mlt_service_attach((mlt_service) producer, pan);
          [_filters addObject: [NSValue valueWithPointer: pan]];
        }
    }
}

- (void)applyPluginEffect:(VEEffect *)effect
               definition:(VEEffectDefinition *)definition
                 toFilter:(mlt_filter)filter
{
  mlt_properties properties = mlt_filter_properties(filter);
  for (VEEffectParameterSpec *spec in definition.parameters)
    mlt_properties_set(properties, [spec.property UTF8String],
      [VENum([effect valueForParameterNamed: spec.name]) UTF8String]);
}

/* frei0r's alphaspot numbers its parameters; its shapes are picked by a
 * value that it spreads over four kinds (rectangle, ellipse, triangle,
 * diamond), and its size counts from the middle to the edge, so half the
 * width and height the user sets. */
- (void)applyMask:(VEEffect *)effect toFilter:(mlt_filter)filter
{
  mlt_properties p = mlt_filter_properties(filter);
  BOOL ellipse = [effect valueForParameterNamed: @"ellipse"] >= 0.5;
  mlt_properties_set(p, "0", ellipse ? "0.3" : "0.0");
  mlt_properties_set(p, "1",
    [VENum([effect valueForParameterNamed: @"center-x"]) UTF8String]);
  mlt_properties_set(p, "2",
    [VENum([effect valueForParameterNamed: @"center-y"]) UTF8String]);
  mlt_properties_set(p, "3",
    [VENum([effect valueForParameterNamed: @"width"] / 2.0) UTF8String]);
  mlt_properties_set(p, "4",
    [VENum([effect valueForParameterNamed: @"height"] / 2.0) UTF8String]);
  mlt_properties_set(p, "6",
    [VENum([effect valueForParameterNamed: @"softness"]) UTF8String]);
}

/* The nine numbers of a grade, named the same way in the model and in
 * the filter apart from the separator. */
- (void)applyGrade:(VEEffect *)effect toFilter:(mlt_filter)filter
{
  mlt_properties properties = mlt_filter_properties(filter);
  for (NSString *band in @[ @"lift", @"gamma", @"gain" ])
    for (NSString *channel in @[ @"r", @"g", @"b" ])
      {
        NSString *name = [NSString stringWithFormat: @"%@-%@", band, channel];
        NSString *property =
          [NSString stringWithFormat: @"%@_%@", band, channel];
        mlt_properties_set(properties, [property UTF8String],
          [VENum([effect valueForParameterNamed: name]) UTF8String]);
      }
}

- (void)applyAudioEffect:(VEAudioEffect *)audioEffect
                 atIndex:(NSUInteger)index
          onClipWithID:(NSString *)clipID
             toProducer:(mlt_producer)producer
{
  VEAudioEffectType type = audioEffect.effectType;
  mlt_filter filter = NULL;

  if (type == VEAudioEffectTypeEQ)
    {
      filter = mlt_factory_filter(_profile, "audiolevel", NULL);
      if (filter)
        {
          mlt_properties fp = mlt_filter_properties(filter);
          double gainDb = [audioEffect valueForParameterNamed: @"gain"];
          mlt_properties_set(fp, "level", [VENum(pow(10.0, gainDb / 20.0)) UTF8String]);
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _audioEffectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _audioEffectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }
  else if (type == VEAudioEffectTypeCompressor)
    {
      /* MLT has no dedicated compressor; sox's compand takes a transfer
       * curve instead of threshold/ratio, so one is built: unity gain
       * below the threshold, then the ratio's slope above it, continued
       * past 0 dB since compand extrapolates a curve's last segment. */
      filter = mlt_factory_filter(_profile, "sox.compand", NULL);
      if (filter)
        {
          mlt_properties fp = mlt_filter_properties(filter);
          double threshold = [audioEffect valueForParameterNamed: @"threshold"];
          double ratio = [audioEffect valueForParameterNamed: @"ratio"];
          double attack = [audioEffect valueForParameterNamed: @"attack"];
          double release = [audioEffect valueForParameterNamed: @"release"];
          double outAtZero = threshold + (0.0 - threshold) / MAX(ratio, 0.01);
          NSString *curve = [NSString stringWithFormat:
            @"%@,%@ -70,-70,%@,%@,0,%@",
            VENum(attack / 1000.0), VENum(release / 1000.0),
            VENum(threshold), VENum(threshold), VENum(outAtZero)];
          mlt_properties_set(fp, "effect", curve.UTF8String);
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _audioEffectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _audioEffectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }
  else if (type == VEAudioEffectTypeReverb)
    {
      /* sox's reverb takes its own six numbers, in percent/ms/dB rather
       * than the model's 0..1 knobs; wetDry has no direct sox equivalent
       * (the filter always keeps the dry signal unless run wet-only), so
       * it becomes how loud the reverb tail is added on top of it. */
      filter = mlt_factory_filter(_profile, "sox.reverb", NULL);
      if (filter)
        {
          mlt_properties fp = mlt_filter_properties(filter);
          double roomSize = [audioEffect valueForParameterNamed: @"roomSize"];
          double damping = [audioEffect valueForParameterNamed: @"damping"];
          double wetDry = [audioEffect valueForParameterNamed: @"wetDry"];
          double wetGainDb = -20.0 + wetDry * 20.0;
          NSString *args = [NSString stringWithFormat: @"%@ %@ %@ 100 0 %@",
            VENum(roomSize * 100.0), VENum(damping * 100.0),
            VENum(roomSize * 100.0), VENum(wetGainDb)];
          mlt_properties_set(fp, "effect", args.UTF8String);
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _audioEffectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _audioEffectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }
  else if (type == VEAudioEffectTypeNormalize)
    {
      /* Single pass, so it needs no analysis run before playback. */
      filter = mlt_factory_filter(_profile, "dynamic_loudness", NULL);
      if (filter)
        {
          mlt_properties fp = mlt_filter_properties(filter);
          double target = [audioEffect valueForParameterNamed: @"target"];
          mlt_properties_set(fp, "target_loudness",
                             [VENum(target) UTF8String]);
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _audioEffectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _audioEffectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }
  else if (type == VEAudioEffectTypeNoiseReduction)
    {
      /* sox's own noisered needs a profile of the noise sampled from a
       * quiet stretch of the SAME clip, a step this effect does not ask
       * the user for; FFmpeg's afftdn needs no such profile, only a
       * reduction amount, so strength maps onto that directly - up to
       * 30 dB, well short of the filter's own 97 dB ceiling, since more
       * starts to eat the wanted sound along with the noise. */
      filter = mlt_factory_filter(_profile, "avfilter.afftdn", NULL);
      if (filter)
        {
          mlt_properties fp = mlt_filter_properties(filter);
          double strength = [audioEffect valueForParameterNamed: @"strength"];
          mlt_properties_set(fp, "av.noise_reduction",
                             [VENum(strength * 30.0) UTF8String]);
          mlt_service_attach((mlt_service) producer, filter);
          [_filters addObject: [NSValue valueWithPointer: filter]];
          NSMutableArray *arr = _audioEffectFiltersByClipID[clipID];
          if (arr == nil)
            {
              arr = [NSMutableArray array];
              _audioEffectFiltersByClipID[clipID] = arr;
            }
          while ([arr count] <= index)
            [arr addObject: [NSNull null]];
          arr[index] = [NSValue valueWithPointer: filter];
        }
    }

  if (!filter)
    NSLog(@"[VEMediaEngine] WARNING: MLT service for audio effect '%@' "
          @"unavailable; effect skipped",
          [VEAudioEffect effectIDForType: type]);
}

- (void)applyTransformToProducer:(mlt_producer)producer forClip:(VEClip *)clip
{
  mlt_filter transform = mlt_factory_filter(_profile, "affine", NULL);
  if (!transform)
    {
      NSLog(@"[VEMediaEngine] WARNING: MLT filter 'affine' unavailable; "
            @"transform skipped for clip %@",
            clip.uniqueID);
      return;
    }

  mlt_properties fp = mlt_filter_properties(transform);

  double radians = clip.rotationDegrees * M_PI / 180.0;
  mlt_properties_set(fp, "rotate", VENum(radians).UTF8String);

  if (clip.flipHorizontal)
    mlt_properties_set(fp, "flip", "horizontal");
  if (clip.flipVertical)
    mlt_properties_set(fp, "flop", "vertical");

  mlt_service_attach((mlt_service) producer, transform);
  [_filters addObject: [NSValue valueWithPointer: transform]];
  _transformFilterByClipID[clip.uniqueID] = [NSValue valueWithPointer: transform];
}

- (void)attachClipFadesToProducer:(mlt_producer)producer
                           forClip:(VEClip *)clip
                            inFrame:(int)inFrame
                       lengthFrames:(int)lengthFrames
{
  if (clip.fadeInSeconds > 0.0)
    {
      mlt_filter fadeIn = mlt_factory_filter(_profile, "brightness", NULL);
      if (fadeIn)
        {
          int fadeFrames = MAX(2, VEFrameForSeconds(clip.fadeInSeconds, _fps));
          mlt_properties fp = mlt_filter_properties(fadeIn);
          mlt_properties_set(fp, "level",
              [[NSString stringWithFormat: @"0=0;%@=1",
                    VENum((double) (fadeFrames - 1))] UTF8String]);
          mlt_service_attach((mlt_service) producer, fadeIn);
          mlt_filter_set_in_and_out(fadeIn, 0, fadeFrames - 1);
          [_filters addObject: [NSValue valueWithPointer: fadeIn]];
          _fadeInFilterByClipID[clip.uniqueID] =
            [NSValue valueWithPointer: fadeIn];
        }
    }

  if (clip.fadeOutSeconds > 0.0)
    {
      mlt_filter fadeOut = mlt_factory_filter(_profile, "brightness", NULL);
      if (fadeOut)
        {
          int fadeFrames = MAX(2, VEFrameForSeconds(clip.fadeOutSeconds, _fps));
          int fadeStart = lengthFrames - fadeFrames;
          mlt_properties fp = mlt_filter_properties(fadeOut);
          mlt_properties_set(fp, "level",
              [[NSString stringWithFormat: @"0=1;%@=0",
                    VENum((double) (fadeFrames - 1))] UTF8String]);
          mlt_service_attach((mlt_service) producer, fadeOut);
          mlt_filter_set_in_and_out(fadeOut, fadeStart, lengthFrames - 1);
          [_filters addObject: [NSValue valueWithPointer: fadeOut]];
           _fadeOutFilterByClipID[clip.uniqueID] =
             [NSValue valueWithPointer: fadeOut];
         }
     }
}

#pragma mark - Playlists and compositing

/* One playlist per model track; blanks fill secondary-track gaps so clip
 * timeline positions map 1:1 onto playlist time. */
#pragma mark - Storyline transitions (SPEC 16)

static NSError *VETransitionServiceError(NSString *service)
{
  return [NSError errorWithDomain: VEMediaEngineErrorDomain
                             code: VEMediaEngineErrorServiceUnavailable
                         userInfo:
                           @{ NSLocalizedDescriptionKey:
                                [NSString stringWithFormat:
                                  _(@"The MLT service '%@' needed for "
                                    @"transitions is unavailable."), service] }];
}

/* Dips and the fades at either end of the storyline go through white only
 * for the white fades; everything else, including a dissolve at an end of
 * the storyline, which has nothing to dissolve with, goes through black. */
static const char *VETransitionColour(VETransitionModel *model)
{
  NSString *tid = model.transitionID;
  if ([tid isEqualToString: VETransitionFadeToWhite]
      || [tid isEqualToString: VETransitionFadeFromWhite])
    return "#ffffffff";
  return "#ff000000";
}

/* luma changes darker pixels of its map first: a ramp rising to the right
 * wipes from left to right, noise gives the random (pixel) dissolve. The
 * map is written as a portable graymap because luma reads those directly. */
- (NSString *)lumaMapForTransition:(VETransitionModel *)model
{
  NSString *tid = model.transitionID;
  BOOL rightwards = [tid isEqualToString: VETransitionWipeRight];
  BOOL leftwards = [tid isEqualToString: VETransitionWipeLeft];
  BOOL random = [tid isEqualToString: VETransitionRandomDissolve];
  if (!rightwards && !leftwards && !random)
    return nil;

  const int width = 320;
  const int height = 180;
  NSMutableData *pgm = [NSMutableData dataWithData:
    [[NSString stringWithFormat: @"P5\n%d %d\n255\n", width, height]
      dataUsingEncoding: NSASCIIStringEncoding]];
  NSMutableData *pixels = [NSMutableData dataWithLength: width * height];
  unsigned char *p = [pixels mutableBytes];
  /* a fixed seed keeps the pixel dissolve the same in preview and export */
  unsigned int seed = 12345;
  for (int y = 0; y < height; y++)
    for (int x = 0; x < width; x++)
      {
        unsigned char value;
        if (random)
          {
            seed = seed * 1103515245u + 12345u;
            value = (unsigned char) (seed >> 16);
          }
        else
          {
            value = (unsigned char) (x * 255 / (width - 1));
            if (leftwards)
              value = 255 - value;
          }
        p[y * width + x] = value;
      }
  [pgm appendData: pixels];

  NSString *dir =
    [NSTemporaryDirectory() stringByAppendingPathComponent:
           [NSString stringWithFormat: @"VideoEdit-lumas-%ld",
                 (long) getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir
                            withIntermediateDirectories: YES
                                                 attributes: nil
                                                      error: nil];
  NSString *path =
    [dir stringByAppendingPathComponent:
           [NSString stringWithFormat: @"%@-%@.pgm", tid,
                 [NSUUID UUID].UUIDString]];
  if (![pgm writeToFile: path atomically: YES])
    return nil;
  [_tempFiles addObject: path];
  return path;
}

/* Where the arriving picture starts, as a part of the frame, and how far
 * it is turned; it always ends filling the frame straight. The numbers
 * follow what the effects machines of broadcast television did: a squeeze
 * comes in from the side, a zoom grows out of the middle, and a fly in
 * arrives turned from the upper right with a border around it. */
typedef struct
{
  double x, y, width, height;   // parts of the frame, 0..1
  double rotationDegrees;
} VEMoveStart;

/* Moves ease in and out rather than travelling at one speed: the effects
 * machines called this smooth motion, and it is what makes a move look
 * driven rather than slid. */
static double VEEasedProgress(double p)
{
  if (p <= 0.0)
    return 0.0;
  if (p >= 1.0)
    return 1.0;
  return p < 0.5 ? 2.0 * p * p : 1.0 - 2.0 * (1.0 - p) * (1.0 - p);
}

static BOOL VEMoveStartForTransition(NSString *transitionID, VEMoveStart *out)
{
  if ([transitionID isEqualToString: VETransitionSqueeze])
    *out = (VEMoveStart){ 1.0, 0.0, 0.0, 1.0, 0.0 };
  else if ([transitionID isEqualToString: VETransitionGrowIn])
    *out = (VEMoveStart){ 0.5, 0.5, 0.0, 0.0, 0.0 };
  else if ([transitionID isEqualToString: VETransitionFlyIn])
    *out = (VEMoveStart){ 0.64, 0.08, 0.30, 0.30, -15.0 };
  else
    return NO;
  return YES;
}

/* The arriving picture travels from where the move starts to the whole
 * frame; qtblend scales it smoothly, so its edges stay clean. */
/* One step of the eased path: the picture's frame and rotation at that
 * moment, in profile pixels. Shared by the move's own transform and by
 * the border, so both trace the same path. */
typedef struct
{
  int frame;
  double x, y, width, height;
  double rotationDegrees;
} VEMoveStep;

/* Enough steps for the eased path to read as one movement. */
static const int kMoveSteps = 8;

static NSArray<NSValue *> *VEMoveStepsForStart(VEMoveStart start, int w,
                                               int h, int frames)
{
  int last = MAX(frames - 1, 1);
  NSMutableArray<NSValue *> *steps = [NSMutableArray array];
  for (int i = 0; i <= kMoveSteps; i++)
    {
      double travelled = VEEasedProgress((double)i / (double)kMoveSteps);
      VEMoveStep step;
      step.frame = (int)lround((double)last * i / (double)kMoveSteps);
      step.x = start.x * (1.0 - travelled) * w;
      step.y = start.y * (1.0 - travelled) * h;
      step.width = (start.width + (1.0 - start.width) * travelled) * w;
      step.height = (start.height + (1.0 - start.height) * travelled) * h;
      step.rotationDegrees = start.rotationDegrees * (1.0 - travelled);
      [steps addObject: [NSValue value: &step withObjCType: @encode(VEMoveStep)]];
    }
  return steps;
}

- (void)setUpMove:(VEMoveStart)start
     onTransition:(mlt_transition)transition
        forFrames:(int)frames
{
  NSMutableArray *rect = [NSMutableArray array];
  NSMutableArray *rotation = [NSMutableArray array];
  for (NSValue *boxed in
       VEMoveStepsForStart(start, _profile->width, _profile->height, frames))
    {
      VEMoveStep step;
      [boxed getValue: &step];
      /* x y WIDTHxHEIGHT OPACITY, as the track compositor writes it; an
       * opacity left out is read as fully transparent. */
      [rect addObject: [NSString stringWithFormat: @"%d=%d %d %dx%d 100",
        step.frame, (int)lround(step.x), (int)lround(step.y),
        (int)lround(step.width), (int)lround(step.height)]];
      [rotation addObject: [NSString stringWithFormat: @"%d=%g",
        step.frame, step.rotationDegrees]];
    }

  mlt_properties p = mlt_transition_properties(transition);
  mlt_properties_set(p, "rect",
                     [[rect componentsJoinedByString: @";"] UTF8String]);
  if (fabs(start.rotationDegrees) > 0.001)
    mlt_properties_set(p, "rotation",
                       [[rotation componentsJoinedByString: @";"] UTF8String]);
  mlt_properties_set_int(p, "compositing", 0);   // over
}

/* The two pictures of a mix live on the tracks of a tractor of their own;
 * filters that belong to only one of them go there. */
static mlt_producer VEMixTrack(mlt_playlist playlist, int index, int track)
{
  mlt_producer entry = mlt_playlist_get_clip(playlist, index);
  if (entry == NULL)
    return NULL;
  mlt_producer parent = mlt_producer_cut_parent(entry);
  mlt_tractor tractor = (mlt_tractor)parent;
  mlt_multitrack tracks = mlt_tractor_multitrack(tractor);
  if (tracks == NULL || track >= mlt_multitrack_count(tracks))
    return NULL;
  return mlt_multitrack_track(tracks, track);
}

/* The border traces the same eased path as the picture, but attaching a
 * pixel filter to the picture itself does not work: inside the move,
 * qtblend asks for that picture pre-scaled to its own animated size, so
 * a filter sitting there is handed a different frame size on every call.
 * MLT's own ffmpeg bridge warns about exactly this ("Changing video
 * frame properties on the fly is not supported by all filters") and
 * hammering it many times a second crashed. Attached to the mix's own
 * output instead, the filter always sees one constant, profile-sized
 * frame; only the box it draws moves. A rotated picture's border is not
 * drawn tilted - drawbox cannot do that - so it is inflated to the
 * rotated picture's bounding box instead of hugging its edges. */
- (void)attachBorderWidth:(double)borderWidth
                    hex:(NSString *)borderHex
                  toMix:(int)mixIndex
                  start:(VEMoveStart)start
                 frames:(int)frames
             inPlaylist:(mlt_playlist)playlist
{
  if (borderWidth <= 0.0)
    return;
  mlt_producer mix = mlt_playlist_get_clip(playlist, mixIndex);
  if (mix == NULL)
    return;
  mlt_filter border = mlt_factory_filter(_profile, "avfilter.drawbox", NULL);
  if (border == NULL)
    return;

  double borderPixels = borderWidth * _profile->height;
  double radians = start.rotationDegrees * M_PI / 180.0;
  double cosA = fabs(cos(radians));
  double sinA = fabs(sin(radians));
  NSMutableArray *xs = [NSMutableArray array];
  NSMutableArray *ys = [NSMutableArray array];
  NSMutableArray *ws = [NSMutableArray array];
  NSMutableArray *hs = [NSMutableArray array];
  for (NSValue *boxed in VEMoveStepsForStart(start, _profile->width,
                                             _profile->height, frames))
    {
      VEMoveStep step;
      [boxed getValue: &step];
      double cx = step.x + step.width / 2.0;
      double cy = step.y + step.height / 2.0;
      /* The rotated picture's own bounding box, then the border margin. */
      double boundW = step.width * cosA + step.height * sinA + 2.0 * borderPixels;
      double boundH = step.width * sinA + step.height * cosA + 2.0 * borderPixels;
      double bx = cx - boundW / 2.0;
      double by = cy - boundH / 2.0;
      [xs addObject: [NSString stringWithFormat: @"%d=%d", step.frame,
        (int)lround(bx)]];
      [ys addObject: [NSString stringWithFormat: @"%d=%d", step.frame,
        (int)lround(by)]];
      [ws addObject: [NSString stringWithFormat: @"%d=%d", step.frame,
        (int)lround(boundW)]];
      [hs addObject: [NSString stringWithFormat: @"%d=%d", step.frame,
        (int)lround(boundH)]];
    }

  mlt_properties bp = mlt_filter_properties(border);
  mlt_properties_set(bp, "av.x", [[xs componentsJoinedByString: @";"] UTF8String]);
  mlt_properties_set(bp, "av.y", [[ys componentsJoinedByString: @";"] UTF8String]);
  mlt_properties_set(bp, "av.w", [[ws componentsJoinedByString: @";"] UTF8String]);
  mlt_properties_set(bp, "av.h", [[hs componentsJoinedByString: @";"] UTF8String]);
  /* drawbox wants 0xRRGGBB or a name, the model keeps #RRGGBB. */
  NSString *colour = [borderHex hasPrefix: @"#"]
    ? [@"0x" stringByAppendingString: [borderHex substringFromIndex: 1]]
    : (borderHex ?: @"white");
  mlt_properties_set(bp, "av.color", colour.UTF8String);
  mlt_properties_set_int(bp, "av.thickness", MAX(2, (int)lround(borderPixels)));
  mlt_service_attach(MLT_PRODUCER_SERVICE(mix), border);
  [_filters addObject: [NSValue valueWithPointer: border]];
}

/* The outgoing picture stands still while the move runs, the way an
 * effects machine froze it in its frame store before flying the new
 * picture in. */
- (void)holdOutgoingOfMixAt:(int)mixIndex inPlaylist:(mlt_playlist)playlist
{
  mlt_producer outgoing = VEMixTrack(playlist, mixIndex, 0);
  if (outgoing == NULL)
    return;
  mlt_filter hold = mlt_factory_filter(_profile, "freeze", NULL);
  if (hold == NULL)
    return;
  mlt_properties_set_position(mlt_filter_properties(hold), "frame",
                              mlt_producer_get_in(outgoing));
  mlt_service_attach(MLT_PRODUCER_SERVICE(outgoing), hold);
  [_filters addObject: [NSValue valueWithPointer: hold]];
}

/* Overlaps playlist entry index with the next one by blending the
 * pictures with luma (and its map for wipes) and the sound with mix, so
 * both crossfade. A move puts the arriving picture over the outgoing one
 * instead, and holds the outgoing one still while it travels. */
- (BOOL)mixEntry:(int)index
      withNextFor:(int)frames
       transition:(VETransitionModel *)model
      colourFirst:(BOOL)colourFirst
       inPlaylist:(mlt_playlist)playlist
          profile:(mlt_profile)profile
            error:(NSError **)error
{
  VEMoveStart move;
  BOOL isMove = model != nil
                && VEMoveStartForTransition(model.transitionID, &move);
  NSString *service = isMove ? @"qtblend" : @"luma";
  mlt_transition picture =
    mlt_factory_transition(profile, service.UTF8String, NULL);
  if (!picture)
    {
      if (error)
        *error = VETransitionServiceError(service);
      return NO;
    }
  if (isMove)
    [self setUpMove: move onTransition: picture forFrames: frames];
  NSString *map = !isMove && model != nil
    ? [self lumaMapForTransition: model] : nil;
  if (map != nil)
    {
      mlt_properties lp = mlt_transition_properties(picture);
      mlt_properties_set(lp, "resource", [map UTF8String]);
      /* a slightly soft edge keeps a wipe from stair-stepping */
      if (![model.transitionID isEqualToString: VETransitionRandomDissolve])
        mlt_properties_set(lp, "softness", "0.05");
    }
  if (mlt_playlist_mix(playlist, index, frames, picture) != 0)
    {
      if (error)
        *error = VETransitionServiceError(@"playlist mix");
      return NO;
    }
  [_transitions addObject: [NSValue valueWithPointer: picture]];
  if (isMove)
    {
      int mixIndex = mlt_playlist_clip_is_mix(playlist, index) ? index : index + 1;
      [self holdOutgoingOfMixAt: mixIndex inPlaylist: playlist];
      [self attachBorderWidth: model.borderWidth
                          hex: model.borderColorHex
                        toMix: mixIndex
                        start: move
                       frames: frames
                   inPlaylist: playlist];
    }
  if (colourFirst)
    {
      /* luma takes the alpha of its first input, and a colour clip there
       * leaves the RGBA preview nearly transparent; running it from the
       * clip backwards gives the same picture with the clip's alpha. */
      mlt_properties lp = mlt_transition_properties(picture);
      mlt_properties_set_int(lp, "a_track", 1);
      mlt_properties_set_int(lp, "b_track", 0);
      mlt_properties_set_int(lp, "reverse", 1);
    }

  mlt_transition sound = mlt_factory_transition(profile, "mix", NULL);
  if (!sound)
    {
      if (error)
        *error = VETransitionServiceError(@"mix");
      return NO;
    }
  mlt_properties mp = mlt_transition_properties(sound);
  mlt_properties_set(mp, "start", "0");
  mlt_properties_set(mp, "end", "1");
  /* the mix follows the shortened first entry, or replaces it when the
   * mix used all of it (a colour clip at the start of the storyline) */
  int mixIndex = mlt_playlist_clip_is_mix(playlist, index) ? index : index + 1;
  if (!mlt_playlist_clip_is_mix(playlist, mixIndex)
      || mlt_playlist_mix_add(playlist, mixIndex, sound) != 0)
    {
      if (error)
        *error = VETransitionServiceError(@"playlist mix");
      return NO;
    }
  [_transitions addObject: [NSValue valueWithPointer: sound]];
  return YES;
}

- (BOOL)insertColour:(VETransitionModel *)model
              frames:(int)frames
             atEntry:(int)index
          inPlaylist:(mlt_playlist)playlist
             profile:(mlt_profile)profile
               error:(NSError **)error
{
  mlt_producer colour =
    mlt_factory_producer(profile, "color", (char *) VETransitionColour(model));
  if (!colour)
    {
      if (error)
        *error = VETransitionServiceError(@"color");
      return NO;
    }
  mlt_properties_set_int(mlt_producer_properties(colour), "length", frames);
  mlt_producer_set_in_and_out(colour, 0, frames - 1);
  mlt_playlist_insert(playlist, colour, index, 0, frames - 1);
  [_clipProducers addObject: [NSValue valueWithPointer: colour]];
  return YES;
}

/* The storyline's clips sit in the playlist at full length; every
 * transition then becomes an MLT mix that overlaps neighbouring entries:
 * dissolves and wipes overlap the two clips (the model already shortened
 * the storyline by that much), dips mix into and out of a colour clip, and
 * the first and last clip fade from and to a colour clip. Boundaries are
 * handled from the last clip backwards because a mix or an inserted colour
 * clip renumbers the entries after it. */
- (BOOL)applyStorylineTransitionsOfClips:(NSArray<VEClip *> *)clips
                              toPlaylist:(mlt_playlist)playlist
                                 profile:(mlt_profile)profile
                                   error:(NSError **)error
{
  VETimeline *timeline = _project.timeline;
  int count = (int) [clips count];
  for (int i = count - 1; i >= 0; i--)
    {
      VEClip *clip = clips[i];
      int length = MAX(1, VEFrameForSeconds(clip.timelineDuration, _fps));
      VETransitionModel *out = clip.transitionOut;
      if (out != nil && i + 1 < count && [out overlapsClips])
        {
          int frames =
            VEFrameForSeconds([timeline overlapAfterClip: clip], _fps);
          if (frames > 0
              && ![self mixEntry: i withNextFor: frames transition: out
                     colourFirst: NO inPlaylist: playlist profile: profile error: error])
            return NO;
        }
      else if (out != nil && i + 1 < count)
        {
          int nextLength =
            MAX(1, VEFrameForSeconds(clips[i + 1].timelineDuration, _fps));
          int half = MIN(VEFrameForSeconds(out.durationSeconds / 2.0, _fps),
                         MIN(length, nextLength) / 2);
          if (half > 0
              && (![self insertColour: out frames: 2 * half atEntry: i + 1
                           inPlaylist: playlist profile: profile error: error]
                  || ![self mixEntry: i + 1 withNextFor: half transition: nil
                         colourFirst: YES inPlaylist: playlist profile: profile error: error]
                  || ![self mixEntry: i withNextFor: half transition: nil
                         colourFirst: NO inPlaylist: playlist profile: profile error: error]))
            return NO;
        }
      else if (out != nil)
        {
          int frames = MIN(VEFrameForSeconds(out.durationSeconds, _fps),
                           length / 2);
          if (frames > 0
              && (![self insertColour: out frames: frames atEntry: i + 1
                           inPlaylist: playlist profile: profile error: error]
                  || ![self mixEntry: i withNextFor: frames transition: nil
                         colourFirst: NO inPlaylist: playlist profile: profile error: error]))
            return NO;
        }

      VETransitionModel *in = clip.transitionIn;
      if (i == 0 && in != nil)
        {
          int frames = MIN(VEFrameForSeconds(in.durationSeconds, _fps),
                           length / 2);
          if (frames > 0
              && (![self insertColour: in frames: frames atEntry: 0
                           inPlaylist: playlist profile: profile error: error]
                  || ![self mixEntry: 0 withNextFor: frames transition: nil
                         colourFirst: YES inPlaylist: playlist profile: profile error: error]))
            return NO;
        }
    }
  return YES;
}

- (mlt_playlist)playlistForTrack:(VETrack *)track
                          isMain:(BOOL)isMain
                           error:(NSError **)error
{
  mlt_playlist playlist = mlt_playlist_new(_profile);
  if (!playlist)
    {
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorServiceUnavailable
                          userInfo:
                            @{ NSLocalizedDescriptionKey:
                                 _(@"The MLT playlist service is "
                                   @"unavailable.") }];
      return NULL;
    }
  [_playlists addObject: [NSValue valueWithPointer: playlist]];

  if (isMain)
    {
      /* The storyline is gapless and its clips are laid out by the model
       * with their transition overlaps, so the clips go in at full length
       * and the boundaries then become mixes. */
      for (VEClip *clip in track.clips)
        {
          mlt_producer producer =
            [self producerForClip: clip inProject: _project error: error];
          if (!producer)
            return NULL;
          mlt_playlist_append(playlist, producer);
        }
      if (![self applyStorylineTransitionsOfClips: track.clips
                                       toPlaylist: playlist
                                          profile: _profile
                                            error: error])
        return NULL;
      return playlist;
    }

  int cursorFrames = 0;
  for (VEClip *clip in track.clips)
    {
      int startFrame = VEFrameForSeconds(clip.timelineStart, _fps);
      int lengthFrames =
        MAX(1, VEFrameForSeconds(clip.timelineDuration, _fps));
      if (startFrame < cursorFrames)
        {
          /* Overlapping secondary clips would need sub-track routing;
           * skip visibly instead of producing a wrong composite. */
          if (!isMain)
            {
              NSLog(@"[VEMediaEngine] WARNING: skipping overlapping clip "
                    @"%@ on secondary track",
                    clip.uniqueID);
              continue;
            }
          startFrame = cursorFrames; /* main storyline never overlaps */
        }
      int gap = startFrame - cursorFrames;
      if (gap > 0)
        mlt_playlist_blank(playlist, gap - 1);

      mlt_producer producer =
        [self producerForClip: clip inProject: _project error: error];
      if (!producer)
        return NULL;
      mlt_playlist_append(playlist, producer);
      cursorFrames = startFrame + lengthFrames;
    }
  return playlist;
}

/* Generates animated start/end geometries for auto-motion presets (SPEC 22).
 * outStartGeo and outEndGeo are in the MLT rect format: "x y widthxheight". */
- (void)autoMotionGeometryForClip:(VEClip *)clip
                        startFrame:(int)startF
                          endFrame:(int)endF
                       outStartGeo:(NSString **)outStartGeo
                         outEndGeo:(NSString **)outEndGeo
{
  (void)startF;

  if (clip.autoMotionPreset == VEAutoMotionPresetNone)
    return;

  /* Auto-motion parameters: 10% shift, 20% zoom */
  const double kShiftFraction = 0.1;
  const double kZoomAmount = 0.2;

  double startScale, endScale;
  double startDx, endDx;
  double startDy, endDy;

  switch (clip.autoMotionPreset)
    {
      case VEAutoMotionPresetSlowZoomIn:
        startScale = 1.0;
        endScale = 1.0 + kZoomAmount;
        startDx = 0.0;
        endDx = 0.0;
        startDy = 0.0;
        endDy = 0.0;
        break;

      case VEAutoMotionPresetSlowZoomOut:
        startScale = 1.0 + kZoomAmount;
        endScale = 1.0;
        startDx = 0.0;
        endDx = 0.0;
        startDy = 0.0;
        endDy = 0.0;
        break;

      case VEAutoMotionPresetPanLeft:
        startScale = 1.0;
        endScale = 1.0;
        startDx = kShiftFraction * _width;
        endDx = -kShiftFraction * _width;
        startDy = 0.0;
        endDy = 0.0;
        break;

      case VEAutoMotionPresetPanRight:
        startScale = 1.0;
        endScale = 1.0;
        startDx = -kShiftFraction * _width;
        endDx = kShiftFraction * _width;
        startDy = 0.0;
        endDy = 0.0;
        break;

      case VEAutoMotionPresetPanAndZoom:
        startScale = 1.0;
        endScale = 1.0 + kZoomAmount;
        startDx = kShiftFraction * _width;
        endDx = -kShiftFraction * _width;
        startDy = 0.0;
        endDy = 0.0;
        break;

      default:
        return;
    }

  double startRw = _width * startScale;
  double startRh = _height * startScale;
  double startRx = (_width - startRw) / 2.0 + startDx;
  double startRy = (_height - startRh) / 2.0 + startDy;
  if (outStartGeo)
    *outStartGeo = [NSString stringWithFormat: @"%@ %@ %@x%@",
                     VENum(startRx), VENum(startRy),
                     VENum(startRw), VENum(startRh)];

  double endRw = _width * endScale;
  double endRh = _height * endScale;
  double endRx = (_width - endRw) / 2.0 + endDx;
  double endRy = (_height - endRh) / 2.0 + endDy;
  if (outEndGeo)
    *outEndGeo = [NSString stringWithFormat: @"%@ %@ %@x%@",
                    VENum(endRx), VENum(endRy),
                    VENum(endRw), VENum(endRh)];
}

- (NSString *)blendModeStringForTrack:(VETrack *)track
{
  if (track.clips.count == 0)
    return nil;

  VEClip *firstClip = track.clips[0];
  if (firstClip.blendMode == VEBlendModeNormal)
    return nil;

  switch (firstClip.blendMode)
    {
      case VEBlendModeMultiply:
        return @"multiply";
      case VEBlendModeScreen:
        return @"screen";
      case VEBlendModeOverlay:
        return @"overlay";
      case VEBlendModeSoftLight:
        return @"softlight";
      case VEBlendModeHardLight:
        return @"hardlight";
      case VEBlendModeDifference:
        return @"difference";
      case VEBlendModeExclusion:
        return @"exclusion";
      default:
        return nil;
    }
}

/* Builds the animated qtblend rect compositing a whole video track onto
 * the background: opacity carries clip opacity, title fades and dissolve
 * fades; motion keyframes become rect geometry. Outside its clips a track
 * is fully transparent. Also emits the parallel rotation animation. */
- (NSString *)rectAnimationForTrack:(VETrack *)track
                  rotationAnimation:(NSString **)outRotation
{
  NSMutableString *rect = [NSMutableString string];
  NSMutableString *rotationAnim = [NSMutableString string];
  VETimeline *timeline = _project.timeline;
  BOOL storyline = track.kind == VETrackKindMain;

  for (VEClip *clip in track.clips)
    {
      int startF = VEFrameForSeconds(clip.timelineStart, _fps);
      int endF = startF +
                 MAX(1, VEFrameForSeconds(clip.timelineDuration, _fps));
      if (storyline)
        {
          /* During a dissolve both clips are in the mixed picture, so each
           * keeps its geometry up to the middle of the overlap; otherwise
           * the keyframes of neighbouring clips would interleave. */
          VEClip *previous = [timeline clipBefore: clip];
          if (previous != nil)
            startF += VEFrameForSeconds(
              [timeline overlapAfterClip: previous] / 2.0, _fps);
          endF -= VEFrameForSeconds([timeline overlapAfterClip: clip] / 2.0,
                                    _fps);
        }
      double opacity = (_opacityFilterByClipID[clip.uniqueID] != nil)
                        ? 100.0
                        : VEClamp(clip.opacity * 100.0, 0.0, 100.0);

      /* Motion keyframes sampled at clip start (constant per clip); the
       * inspector UI subset treats them as constants anyway (SPEC 24).
       * Auto-motion presets override this with animated geometry (SPEC 22). */
      double scale;
      double dx;
      double dy;

      if (clip.autoMotionPreset != VEAutoMotionPresetNone)
        {
          /* Auto-motion uses its own animated geometry; scale/dx/dy are not used */
          scale = 1.0;
          dx = 0.0;
          dy = 0.0;
        }
      else
        {
          scale = clip.scaleKeyframes.isEmpty ? 1.0 : [clip.scaleKeyframes valueAtTime: 0];
          dx = clip.positionXKeyframes.isEmpty ? 0.0 : [clip.positionXKeyframes valueAtTime: 0];
          dy = clip.positionYKeyframes.isEmpty ? 0.0 : [clip.positionYKeyframes valueAtTime: 0];
        }

      double rotation =
        clip.rotationKeyframes.isEmpty ? 0.0 : [clip.rotationKeyframes valueAtTime: 0];

      double rw = _width * scale;
      double rh = _height * scale;
      double rx = (_width - rw) / 2.0 + dx;
      double ry = (_height - rh) / 2.0 + dy;
      NSString *geometry =
        [NSString stringWithFormat: @"%@ %@ %@x%@", VENum(rx), VENum(ry),
              VENum(rw), VENum(rh)];

      double fadeInSeconds =
        [clip.titlePayload[VETitleFadeInSecondsKey] doubleValue];
      double fadeOutSeconds =
        [clip.titlePayload[VETitleFadeOutSecondsKey] doubleValue];
      /* Overlay and title clips have no neighbour to mix with; their
       * transitions fade the layer itself. The storyline mixes instead. */
      if (!storyline && clip.transitionIn != nil
          && ![clip.transitionIn.transitionID isEqualToString: VETransitionCut])
        fadeInSeconds = MAX(fadeInSeconds, clip.transitionIn.durationSeconds);
      if (!storyline && clip.transitionOut != nil
          && ![clip.transitionOut.transitionID isEqualToString: VETransitionCut])
        fadeOutSeconds =
          MAX(fadeOutSeconds, clip.transitionOut.durationSeconds);

      if (rect.length > 0)
        [rect appendString: @";"];
      if (startF > 0)
        [rect appendFormat: @"%@=0 0 0x0 0;", VENum((double) startF)];

      /* For auto-motion presets, generate animated geometry */
      if (clip.autoMotionPreset != VEAutoMotionPresetNone)
        {
          NSString *startGeo = nil;
          NSString *endGeo = nil;
          [self autoMotionGeometryForClip: clip
                                startFrame: startF
                                  endFrame: endF
                               outStartGeo: &startGeo
                                 outEndGeo: &endGeo];
          if (startGeo && endGeo)
            {
              /* Fade in from transparent, hold start geometry, animate to end, fade out */
              int fi = VEFrameForSeconds(
                VEClamp(fadeInSeconds, 0.0, clip.timelineDuration), _fps);
              int foStart = endF - VEFrameForSeconds(
                VEClamp(fadeOutSeconds, 0.0, clip.timelineDuration), _fps);

              if (fi > 1)
                [rect appendFormat: @"%@=%@ %@;%@=%@ %@",
                     VENum((double) startF), startGeo, VENum(0.0),
                     VENum((double) (startF + fi)), startGeo, VENum(opacity)];
              else
                [rect appendFormat: @"%@=%@ %@",
                     VENum((double) startF), startGeo, VENum(opacity)];

              int holdEnd = foStart > startF + fi + 1 ? foStart : startF + fi + 1;
              if (holdEnd > startF + fi)
                [rect appendFormat: @"%@=%@ %@;", VENum((double) holdEnd), startGeo, VENum(opacity)];

              if (holdEnd < endF - 1)
                [rect appendFormat: @"%@=%@ %@;", VENum((double) (endF - 1)), endGeo, VENum(opacity)];

              [rect appendFormat: @"%@=0 0 0x0 0", VENum((double) endF)];
            }
        }
      else
        {
          /* Standard clip with constant geometry and fade handling */
          int fi = VEFrameForSeconds(
            VEClamp(fadeInSeconds, 0.0, clip.timelineDuration), _fps);
          if (fi > 1)
            [rect appendFormat: @"%@=%@ %@;%@=%@ %@",
                  VENum((double) startF), geometry, VENum(0.0),
                  VENum((double) (startF + fi)), geometry, VENum(opacity)];
          else
            [rect appendFormat: @"%@=%@ %@", VENum((double) startF), geometry,
                  VENum(opacity)];

          int foStart =
            endF -
            VEFrameForSeconds(
              VEClamp(fadeOutSeconds, 0.0, clip.timelineDuration), _fps);
          if (foStart > startF + fi + 1)
            {
              [rect appendFormat: @";%@=%@ %@", VENum((double) foStart),
                    geometry, VENum(opacity)];
            }
          [rect appendFormat: @";%@=%@ %@", VENum((double) (endF - 1)),
                geometry, VENum(opacity)];
          [rect appendFormat: @";%@=0 0 0x0 0", VENum((double) endF)];
        }

      if (fabs(rotation) > 1e-9)
        {
          if (rotationAnim.length)
            [rotationAnim appendString: @";"];
          [rotationAnim appendFormat: @"%@=%@", VENum((double) startF),
                VENum(rotation)];
        }
    }

  if (!rect.length)
    [rect appendString: @"0=0 0 0x0 0"];
  if (outRotation)
    *outRotation = rotationAnim.length ? rotationAnim : nil;
  return rect;
}

#pragma mark - Synchronization

/* Bottom to top: the storyline, overlays from the lowest row upwards (the
 * reverse of the display order, where newer overlays sit on top), title
 * tracks, then audio tracks, which composite nothing. */
- (NSArray<VETrack *> *)compositeOrderForTimeline:(VETimeline *)timeline
{
  NSMutableArray<VETrack *> *order = [NSMutableArray array];
  for (VETrack *track in timeline.tracks)
    if (track.kind == VETrackKindMain)
      [order addObject: track];
  for (VETrack *track in [[timeline tracksInDisplayOrder] reverseObjectEnumerator])
    if (track.kind == VETrackKindOverlay)
      [order addObject: track];
  for (VETrack *track in timeline.tracks)
    if (track.kind == VETrackKindTitles)
      [order addObject: track];
  for (VETrack *track in timeline.tracks)
    if (track.kind == VETrackKindMusic)
      [order addObject: track];
  return order;
}

- (void)projectDidChange
{
  _graphIsStale = YES;
  [self invalidateFrameCache];
}

/* Whether there is a graph that shows the project as it is now. */
- (BOOL)graphIsReady
{
  if (_graphIsStale && _project != nil)
    {
      NSError *error = nil;
      if (![self synchronizeWithProject: _project error: &error])
        {
          NSLog(@"[VEMediaEngine] the film cannot be shown: %@",
                error.localizedDescription);
          return NO;
        }
    }
  return _tractor != NULL;
}

- (BOOL)synchronizeWithProject:(VEProject *)project
                    error:(NSError **)error
{
  _graphIsStale = NO;
  if (error)
    *error = nil;
  /* Module lazy-loading can reset the process locale behind our back;
   * re-pin the numeric locale before anything parses numbers. */
  setlocale(LC_NUMERIC, "C");

  if (!project || !project.settings)
    {
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorBadSettings
                          userInfo:
                            @{ NSLocalizedDescriptionKey:
                                 _(@"The project has no settings.") }];
      return NO;
    }
  if (![self ensureProfileWithSettings: project.settings error: error])
    return NO;

  [_project release];
  _project = [project retain];

  [self destroyGraph];

  [self clearTempFiles];
  [_rotationAnimations removeAllObjects];

  double totalSeconds = project.timeline.totalDuration;
  if (totalSeconds <= 0.0)
    totalSeconds = 1.0 / _fps;

  _tractor = mlt_tractor_new();

  if (!_tractor)
    {
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorServiceUnavailable
                          userInfo:
                            @{ NSLocalizedDescriptionKey:
                                 _(@"The MLT tractor could not be created.")
                              }];
      return NO;
    }
  mlt_field field = mlt_tractor_field(_tractor);
  mlt_multitrack multitrack = mlt_field_multitrack(field);

  /* Background guarantees a valid full-frame composite even for empty or
   * gapped stretches and defines the overall graph length. */
  _backgroundProducer =
    mlt_factory_producer(_profile, "color", (char *) "#000000");
  if (!_backgroundProducer)
    {
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorServiceUnavailable
                          userInfo:
                            @{ NSLocalizedDescriptionKey:
                                 _(@"The MLT colour producer is unavailable.")
                              }];
      return NO;
    }
  int totalFrames = VEFrameForSeconds(totalSeconds, _fps);
  mlt_properties bgProps = mlt_producer_properties(_backgroundProducer);
  mlt_properties_set_int(bgProps, "length", totalFrames);
  mlt_producer_set_in_and_out(_backgroundProducer, 0, totalFrames - 1);
  mlt_multitrack_connect(multitrack, _backgroundProducer, 0);

  /* Track order matters: lower multitrack indices composite first, so the
   * background sits at 0 and every track after it lands above the ones
   * before. Audio tracks get no compositor. */
  NSArray<VETrack *> *orderedTracks =
    [self compositeOrderForTimeline: project.timeline];

  BOOL anyTrackSoloed = NO;
  for (VETrack *track in orderedTracks)
    {
      if (track.soloed)
        {
          anyTrackSoloed = YES;
          break;
        }
    }

  /* Multitrack slots must stay contiguous: MLT's refresh walks every
   * slot up to the highest connected index and dereferences NULL holes,
   * so an empty middle track (e.g. no overlays but titles present) must
   * shift later tracks down into the next free slot. */
  int slot = 1;
  for (VETrack *track in orderedTracks)
    {
      if (track.clips.count == 0)
        continue;

      BOOL trackMuted = track.muted;
      BOOL trackShouldPlay = !trackMuted && (!anyTrackSoloed || track.soloed);
      if (!trackShouldPlay)
        continue;

      mlt_playlist playlist =
        [self playlistForTrack: track
                        isMain: track.kind == VETrackKindMain
                         error: error];
      if (!playlist)
        return NO;
      [self applyMixForTrack: track
                 toPlaylist: playlist];
      mlt_multitrack_connect(multitrack, mlt_playlist_producer(playlist),
                             slot);
      if (track.mediaType != VETrackMediaTypeVideo)
        {
          slot++;
          continue;
        }

      mlt_transition composite =
        mlt_factory_transition(_profile, "qtblend", NULL);
      if (!composite)
        {
          if (error)
            *error =
              [NSError errorWithDomain: VEMediaEngineErrorDomain
                                  code: VEMediaEngineErrorServiceUnavailable
                              userInfo:
                                @{ NSLocalizedDescriptionKey:
                                     _(@"The qtblend compositor is required "
                                       @"but unavailable.") }];
          return NO;
        }
      NSString *rotationAnim = nil;
      mlt_properties cp = mlt_transition_properties(composite);
      mlt_properties_set(cp, "rect",
          [[self rectAnimationForTrack: track
                     rotationAnimation: &rotationAnim] UTF8String]);
      if (rotationAnim)
        mlt_properties_set(cp, "rotation", rotationAnim.UTF8String);

      NSString *blendStr = [self blendModeStringForTrack: track];
      if (blendStr != nil)
        mlt_properties_set(cp, "blend", [blendStr UTF8String]);

      mlt_field_plant_transition(field, composite, 0, slot);
      [_transitions addObject: [NSValue valueWithPointer: composite]];
      slot++;
    }

  [self attachSubtitlesForProject: project];

  _pipTotalFrames = totalFrames;
  _pipStale = YES;

  [self closeSourcesBeyondUse];
  _durationSeconds = (double) totalFrames / _fps;
  return YES;
}

/* Subtitles are burned into the finished picture, so the filter sits on
 * the tractor rather than on a clip. FFmpeg's subtitle filter reads a
 * file, so the project's lines are written next to the graph; the file
 * lives as long as this graph does, because the export reads it again
 * when melt runs. */
- (void)attachSubtitlesForProject:(VEProject *)project
{
  [self removeSubtitleFile];
  if ([project.subtitles count] == 0 || _tractor == NULL)
    return;

  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"VideoEdit-subtitles-%@.srt",
              [[NSUUID UUID] UUIDString]]];
  NSError *error = nil;
  if (![VESubtitleFile writeSubtitles: project.subtitles
                                toURL: [NSURL fileURLWithPath: path]
                                error: &error])
    {
      NSLog(@"[VEMediaEngine] WARNING: the subtitles could not be written "
            @"(%@); the film is rendered without them",
            [error localizedDescription]);
      return;
    }

  mlt_filter filter =
    mlt_factory_filter(_profile, "avfilter.subtitles", NULL);
  if (!filter)
    {
      NSLog(@"[VEMediaEngine] WARNING: the subtitle filter is unavailable; "
            @"the film is rendered without subtitles");
      [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
      return;
    }

  mlt_properties properties = mlt_filter_properties(filter);
  mlt_properties_set(properties, "av.filename", [path UTF8String]);
  mlt_service_attach((mlt_service) _tractor, filter);
  [_filters addObject: [NSValue valueWithPointer: filter]];
  _subtitleFilePath = [path copy];
}

- (void)removeSubtitleFile
{
  if (_subtitleFilePath == nil)
    return;
  [[NSFileManager defaultManager] removeItemAtPath: _subtitleFilePath
                                             error: NULL];
  [_subtitleFilePath release];
  _subtitleFilePath = nil;
}

#pragma mark - Picture-in-Picture

- (void)buildPiPTractorForProject:(VEProject *)project totalFrames:(int)totalFrames
{
  if (_pipTractor)
    {
      mlt_tractor_close(_pipTractor);
      _pipTractor = NULL;
    }
  if (_pipProfile)
    {
      mlt_profile_close(_pipProfile);
      _pipProfile = NULL;
    }

  /* Create a separate profile for PiP to allow independent seeking. */
  _pipProfile = mlt_profile_init(NULL);
  if (!_pipProfile)
    return;
  memcpy(_pipProfile, _profile, sizeof(*_profile));

  _pipTractor = mlt_tractor_new();
  if (!_pipTractor)
    {
      mlt_profile_close(_pipProfile);
      _pipProfile = NULL;
      return;
    }

  mlt_field pipField = mlt_tractor_field(_pipTractor);
  mlt_multitrack pipMultitrack = mlt_field_multitrack(pipField);

  /* Background for PiP. */
  mlt_producer pipBg =
    mlt_factory_producer(_pipProfile, "color", (char *) "#000000");
  if (!pipBg)
    {
      mlt_tractor_close(_pipTractor);
      _pipTractor = NULL;
      mlt_profile_close(_pipProfile);
      _pipProfile = NULL;
      return;
    }
  mlt_properties pipBgProps = mlt_producer_properties(pipBg);
  mlt_properties_set_int(pipBgProps, "length", totalFrames);
  mlt_producer_set_in_and_out(pipBg, 0, totalFrames - 1);
  mlt_multitrack_connect(pipMultitrack, pipBg, 0);
  /* The multitrack holds its own reference from here on. */
  mlt_producer_close(pipBg);

  /* Mirror the main storyline for PiP. */
  VETrack *mainTrack = project.timeline.mainTrack;
  if (mainTrack && mainTrack.clips.count > 0)
    {
      mlt_playlist pipPlaylist = [self pipPlaylistForTrack: mainTrack
                                             withProfile: _pipProfile];
      if (pipPlaylist)
        {
          mlt_multitrack_connect(pipMultitrack,
                                 mlt_playlist_producer(pipPlaylist), 1);
          mlt_playlist_close(pipPlaylist);
        }
    }

  (void)pipField;
}

- (mlt_playlist)pipPlaylistForTrack:(VETrack *)track withProfile:(mlt_profile)profile
{
  mlt_playlist playlist = mlt_playlist_init();
  if (!playlist)
    return NULL;

  for (VEClip *clip in track.clips)
    {
      mlt_producer clipProducer = [self pipProducerForClip: clip
                                                inProject: _project
                                                 profile: profile];
      if (clipProducer)
        {
          /* The playlist keeps its own reference to what it plays. */
          mlt_playlist_append(playlist, clipProducer);
          mlt_producer_close(clipProducer);
        }
    }
  /* Without the same mixes the mirrored storyline would run longer than
   * the real one as soon as a dissolve overlaps two clips. */
  if (![self applyStorylineTransitionsOfClips: track.clips
                                   toPlaylist: playlist
                                      profile: profile
                                        error: NULL])
    NSLog(@"[VEMediaEngine] WARNING: picture in picture shows the "
          @"storyline without its transitions");

  mlt_producer playlistProducer = mlt_playlist_producer(playlist);
  int length = mlt_producer_get_length(playlistProducer);
  if (length > 0)
    {
      mlt_producer_set_in_and_out(playlistProducer, 0, length - 1);
    }
  return playlist;
}

- (mlt_producer)pipProducerForClip:(VEClip *)clip
                         inProject:(VEProject *)project
                          profile:(mlt_profile)profile
{
  NSString *resource = nil;
  double speed = fabs(clip.speed - 1.0) > 1e-9 ? clip.speed : 1.0;

  if (clip.isTitleClip)
    {
      NSError *error = nil;
      NSString *png = [self renderTitlePNG: clip.titlePayload error: &error];
      if (!png)
        return NULL;
      resource = png;
    }
  else
    {
      VEMediaAsset *asset = [project assetWithID: clip.assetID];
      if (!asset || !asset.fileURL)
        return NULL;
      if (_useProxies)
        {
          NSString *proxyPath = [[VEProxyManager sharedManager]
                                  proxyPathForAsset: asset];
          resource = proxyPath ?: asset.fileURL.path;
        }
      else
        {
          resource = asset.fileURL.path;
        }
    }

  mlt_producer producer =
    mlt_factory_producer(profile, NULL, resource.fileSystemRepresentation);
  if (!producer)
    return NULL;

  int inFrame = VEFrameForSeconds(clip.sourceIn, _fps);
  int lengthFrames = VEFrameForSeconds(clip.timelineDuration, _fps);
  if (lengthFrames < 1)
    lengthFrames = 1;

  if (speed != 1.0)
    {
      NSString *warpResource =
        [NSString stringWithFormat: @"%@:%@", VENum(speed), resource];
      mlt_producer speedProducer =
        mlt_factory_producer(profile, "timewarp",
                             warpResource.fileSystemRepresentation);
      if (speedProducer)
        {
          mlt_producer_close(producer);
          producer = speedProducer;
        }
    }

  mlt_producer_set_in_and_out(producer, inFrame, inFrame + lengthFrames - 1);
  return producer;
}

/* What the sound of a moment looks like, as sixteen bands from low to
 * high, each between nothing and full. The viewer draws these; they come
 * from the frame's own audio, so what is drawn is what is heard. */
- (NSArray<NSNumber *> *)audioFrequencyBandsAtTime:(double)seconds
{
  if (![self graphIsReady])
    return nil;
  setlocale(LC_NUMERIC, "C");

  double dur = [self duration];
  if (seconds < 0.0)
    seconds = 0.0;
  if (dur > 0.0 && seconds >= dur)
    seconds = MAX(0.0, dur - 0.5 / _fps);
  mlt_producer_seek(MLT_TRACTOR_PRODUCER(_tractor),
                    VEFrameForSeconds(seconds, _fps));

  mlt_frame frame = NULL;
  if (mlt_service_get_frame(MLT_TRACTOR_SERVICE(_tractor), &frame, 0) != 0
      || frame == NULL)
    return nil;

  mlt_audio_format format = mlt_audio_float;
  int frequency = 48000;
  int channels = 2;
  int samples = mlt_audio_calculate_frame_samples(_fps, frequency,
                                                  mlt_frame_get_position(frame));
  float *audio = NULL;
  if (mlt_frame_get_audio(frame, (void **) &audio, &format, &frequency,
                          &channels, &samples) != 0
      || audio == NULL || samples <= 0 || channels <= 0)
    {
      mlt_frame_close(frame);
      return nil;
    }

  /* One plan and one pair of buffers for the life of the process: the
   * engine is used from its owning thread only, and building a plan per
   * frame would cost more than the transform. */
  static const int kWindow = 512;
  static double *input = NULL;
  static double *output = NULL;
  static fftw_plan plan = NULL;
  if (plan == NULL)
    {
      input = (double *) fftw_malloc(sizeof(double) * kWindow);
      output = (double *) fftw_malloc(sizeof(double) * kWindow);
      if (input == NULL || output == NULL)
        {
          mlt_frame_close(frame);
          return nil;
        }
      plan = fftw_plan_r2r_1d(kWindow, input, output, FFTW_R2HC,
                              FFTW_MEASURE);
    }

  /* Channels mixed down, and a Hann window so a tone does not smear
   * across the whole spectrum. */
  int usable = MIN(samples, kWindow);
  for (int i = 0; i < kWindow; i++)
    {
      double value = 0.0;
      if (i < usable)
        {
          for (int c = 0; c < channels; c++)
            value += audio[i * channels + c];
          value /= (double) channels;
          double window =
            0.5 * (1.0 - cos(2.0 * M_PI * (double) i / (kWindow - 1)));
          value *= window;
        }
      input[i] = value;
    }
  fftw_execute(plan);

  /* Half-complex output: magnitudes of the first half of the spectrum,
   * gathered into bands that grow towards the high end, the way hearing
   * does. */
  static const int kBands = 16;
  NSMutableArray<NSNumber *> *bands =
    [NSMutableArray arrayWithCapacity: kBands];
  int bins = kWindow / 2;
  for (int band = 0; band < kBands; band++)
    {
      double lowEdge = pow((double) bins, (double) band / kBands);
      double highEdge = pow((double) bins, (double) (band + 1) / kBands);
      int first = MAX(1, (int) lowEdge);
      int last = MIN(bins - 1, MAX(first, (int) highEdge));

      double peak = 0.0;
      for (int bin = first; bin <= last; bin++)
        {
          double real = output[bin];
          double imaginary = output[kWindow - bin];
          double magnitude = sqrt(real * real + imaginary * imaginary)
                             / (double) (kWindow / 2);
          if (magnitude > peak)
            peak = magnitude;
        }

      /* Loudness is heard in decibels, so the bar follows them: -80 dB
       * is the bottom of the scale, 0 dB the top. */
      double decibels = 20.0 * log10(MAX(peak, 1e-9));
      double level = (decibels + 80.0) / 80.0;
      [bands addObject: @(MAX(0.0, MIN(1.0, level)))];
    }

  mlt_frame_close(frame);
  return bands;
}

/* The picture of an MLT frame, scaled by MLT to the given size; the
 * frame is closed either way. */
- (NSImage *)imageOfFrame:(mlt_frame)mltFrame width:(int)outW height:(int)outH
{
  uint8_t *buffer = NULL;
  mlt_image_format format = mlt_image_rgba;
  int result =
    mlt_frame_get_image(mltFrame, &buffer, &format, &outW, &outH, 0);
  if (result != 0 || !buffer)
    {
      mlt_frame_close(mltFrame);
      return nil;
    }

  NSBitmapImageRep *rep =
    [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                            pixelsWide: outW
                                            pixelsHigh: outH
                                         bitsPerSample: 8
                                        samplesPerPixel: 4
                                               hasAlpha: YES
                                                isPlanar: NO
                                          colorSpaceName:
                                            NSCalibratedRGBColorSpace
                                             bytesPerRow: 0
                                            bitsPerPixel: 0];
  if (!rep)
    {
      mlt_frame_close(mltFrame);
      return nil;
    }
  memcpy(rep.bitmapData, buffer, (size_t) outW * (size_t) outH * 4);
  mlt_frame_close(mltFrame);

  NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize(outW, outH)];
  [image addRepresentation: rep];
  [rep release];
  /* A frame is drawn about once. Cached, GNUstep would keep a copy of it
   * in the X server, in a hidden window, for as long as the frame cache
   * holds the image: a pixmap per frame played. */
  [image setCacheMode: NSImageCacheNever];
  return [image autorelease];
}

- (NSImage *)renderPiPFrameAtTime:(double)seconds
{
  if (![self graphIsReady])
    return nil;
  if (_pipStale)
    {
      [self buildPiPTractorForProject: _project
                          totalFrames: _pipTotalFrames];
      _pipStale = NO;
    }
  if (!_pipTractor)
    return nil;
  setlocale(LC_NUMERIC, "C");

  double dur = [self duration];
  if (seconds < 0.0)
    seconds = 0.0;
  if (dur > 0.0 && seconds >= dur)
    seconds = MAX(0.0, dur - 0.5 / _fps);
  int frame = VEFrameForSeconds(seconds, _fps);

  mlt_producer_seek(MLT_TRACTOR_PRODUCER(_pipTractor), frame);

  mlt_frame mltFrame = NULL;
  if (mlt_service_get_frame(MLT_TRACTOR_SERVICE(_pipTractor), &mltFrame, 0) !=
        0 ||
      !mltFrame)
    return nil;

  /* Fixed small size for PiP preview. */
  int outW = 320;
  int outH = 180;

  return [self imageOfFrame: mltFrame width: outW height: outH];
}

#pragma mark - Preview

- (double)duration
{
  if ([self graphIsReady])
    {
      int frames =
        (int) mlt_producer_get_length(MLT_TRACTOR_PRODUCER(_tractor));
      if (frames > 0 && _fps > 0.0)
        return (double) frames / _fps;
    }
  return _durationSeconds;
}

- (void)setPreviewSize:(NSSize)size
{
  if (size.width < 16 || size.height < 16)
    return;
  if (!NSEqualSizes(size, _previewSize))
    [self invalidateFrameCache];
  _previewSize = size;
}

- (void)invalidateFrameCache
{
  [_frameCache removeAllObjects];
  [_frameCacheOrder removeAllObjects];
  _frameCacheBytes = 0;
}

- (NSUInteger)frameCacheByteCount
{
  return _frameCacheBytes;
}

- (NSUInteger)frameCacheByteLimit
{
  return kVEFrameCacheByteLimit;
}

- (void)cacheFrame:(NSImage *)image atFrame:(int)frame
{
  NSSize size = [image size];
  NSUInteger bytes = (NSUInteger)size.width * (NSUInteger)size.height * 4;
  if (bytes > kVEFrameCacheByteLimit)
    return;
  while (_frameCacheBytes + bytes > kVEFrameCacheByteLimit
         && [_frameCacheOrder count] > 0)
    {
      NSNumber *oldest = [_frameCacheOrder objectAtIndex: 0];
      NSSize oldSize = [_frameCache[oldest] size];
      _frameCacheBytes -=
        (NSUInteger)oldSize.width * (NSUInteger)oldSize.height * 4;
      [_frameCache removeObjectForKey: oldest];
      [_frameCacheOrder removeObjectAtIndex: 0];
    }
  NSNumber *key = @(frame);
  _frameCache[key] = image;
  [_frameCacheOrder addObject: key];
  _frameCacheBytes += bytes;
}

- (NSImage *)renderFrameAtTime:(double)seconds
{
  if (![self graphIsReady])
    return nil;
  setlocale(LC_NUMERIC, "C");
  double dur = self.duration;
  if (seconds < 0.0)
    seconds = 0.0;
  if (dur > 0.0 && seconds >= dur)
    seconds = MAX(0.0, dur - 0.5 / _fps);
  int frame = VEFrameForSeconds(seconds, _fps);

  NSNumber *key = @(frame);
  NSImage *cached = _frameCache[key];
  if (cached != nil)
    {
      [_frameCacheOrder removeObject: key];
      [_frameCacheOrder addObject: key];
      return [[cached retain] autorelease];
    }

  mlt_producer_seek(MLT_TRACTOR_PRODUCER(_tractor), frame);
  mlt_frame mltFrame = NULL;
  if (mlt_service_get_frame(MLT_TRACTOR_SERVICE(_tractor), &mltFrame, 0) !=
        0 ||
      !mltFrame)
    return nil;

  /* Fit the profile aspect into the preview size; passing the desired
   * dimensions into get_image makes MLT scale the RGBA buffer. */
  double fit = MIN((double) _previewSize.width / (double) _width,
                   (double) _previewSize.height / (double) _height);
  if (!(fit > 0.0))
    fit = 1.0;
  int outW = MAX(16, (int) ((double) _width * fit));
  int outH = MAX(16, (int) ((double) _height * fit));

  NSImage *image = [self imageOfFrame: mltFrame width: outW height: outH];
  if (image != nil)
    [self cacheFrame: image atFrame: frame];
  return image;
}

#pragma mark - XML

- (NSString *)mltXMLString
{
  if (![self graphIsReady])
    return nil;
  setlocale(LC_NUMERIC, "C");

  NSString *path =
    [NSTemporaryDirectory() stringByAppendingPathComponent:
           [NSString stringWithFormat: @"VideoEdit-%@.xml",
                 [NSUUID UUID].UUIDString]];
  /* The destination must go in as the consumer resource argument (same
   * as the melt CLI's "xml:<path>" form); the xml consumer ignores a
   * "target" property and would dump the document to stdout instead. */
  mlt_consumer consumer =
    mlt_factory_consumer(_profile, "xml", path.fileSystemRepresentation);
  if (!consumer)
    return nil;
  mlt_consumer_connect(consumer, MLT_TRACTOR_SERVICE(_tractor));
  mlt_consumer_start(consumer);
  /* The xml consumer serializes synchronously during start; the bounded
   * wait guards against pathological plugin behaviour only. */
  int waited = 0;
  while (!mlt_consumer_is_stopped(consumer) && waited++ < 500)
    usleep(20000);
  mlt_consumer_close(consumer);

  NSString *xml =
    [NSString stringWithContentsOfFile: path
                               encoding: NSUTF8StringEncoding
                                  error: nil];
  [[NSFileManager defaultManager] removeItemAtPath: path error: nil];
  return xml;
}

+ (NSString *)exportXMLStringForProject:(VEProject *)project
                                  width:(NSInteger)width
                                 height:(NSInteger)height
                                    fps:(double)fps
                                  error:(NSError **)error
{
  if (project == nil || width <= 0 || height <= 0 || fps <= 0.0)
    {
      if (error)
        *error =
          [NSError errorWithDomain: VEMediaEngineErrorDomain
                              code: VEMediaEngineErrorRenderFailed
                          userInfo:
                @{ NSLocalizedDescriptionKey:
                     _(@"The export settings do not describe a film.") }];
      return nil;
    }

  /* Through the save format, so the export never shares model objects
   * with the document it renders while the user keeps editing. */
  VEProject *copy = [VEProject projectWithPlist:
                                 [project plistRepresentation]];
  copy.settings.width = (int) width;
  copy.settings.height = (int) height;
  copy.settings.fps = fps;

  VEMLTEngine *engine = [VEMLTEngine new];
  engine.useProxies = NO;
  NSString *xml = nil;
  if ([engine synchronizeWithProject: copy error: error])
    xml = [[[engine mltXMLString] retain] autorelease];
  [engine release];
  [copy release];

  if (xml == nil && error != NULL && *error == nil)
    *error = [NSError errorWithDomain: VEMediaEngineErrorDomain
                                 code: VEMediaEngineErrorRenderFailed
                             userInfo:
                @{ NSLocalizedDescriptionKey:
                     _(@"The render graph could not be serialized.") }];
  return xml;
}

#pragma mark - Filter updates for live editing

- (void)updateVolume:(double)volume onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  NSValue *boxed = _volumeFilterByClipID[clipID];
  if (boxed == nil)
    return;
  mlt_filter volumeFilter;
  [boxed getValue: &volumeFilter];
  if (volumeFilter == NULL)
    return;
  mlt_properties vp = mlt_filter_properties(volumeFilter);
  mlt_properties_set(vp, "level", [VENum(volume) UTF8String]);
}

- (void)updateOpacity:(double)opacity onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  NSValue *boxed = _opacityFilterByClipID[clipID];
  if (boxed == nil)
    return;
  mlt_filter opacityFilter;
  [boxed getValue: &opacityFilter];
  if (opacityFilter == NULL)
    return;

  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil)
    return;

  /* Keyframes and fades are an animation that one value cannot replace,
   * so the filter is made again from the clip. */
  if (!clip.opacityKeyframes.isEmpty || clip.opacityFadeInDuration > 0.0
      || clip.opacityFadeOutDuration > 0.0)
    {
      [self rebuildOpacityFilterForClip: clip];
      return;
    }
  mlt_properties_set(mlt_filter_properties(opacityFilter), "alpha",
                     [VENum(opacity) UTF8String]);
}

- (mlt_filter)newOpacityFilterForClip:(VEClip *)clip
                              inFrame:(int)inFrame
                         lengthFrames:(int)lengthFrames
{
  mlt_filter opacityFilter =
    mlt_factory_filter(_profile, "brightness", NULL);
  if (opacityFilter)
    {
      mlt_properties bp = mlt_filter_properties(opacityFilter);
      mlt_properties_set(bp, "level", "1");

      double clipDuration = clip.timelineDuration;
      int fadeInFrames = MAX(0, VEFrameForSeconds(clip.opacityFadeInDuration, _fps));
      int fadeOutFrames = MAX(0, VEFrameForSeconds(clip.opacityFadeOutDuration, _fps));
      int totalFrames = lengthFrames;

      NSMutableString *animStr = [NSMutableString string];

      if (!clip.opacityKeyframes.isEmpty)
        {
          NSString *kfAnim = [self animationStringForKeyframes: clip.opacityKeyframes
                                                  defaultValue: clip.opacity
                                                   clipSeconds: clipDuration
                                                  offsetFrames: inFrame];

          if (clip.opacityFadeInDuration > 0.0 && fadeInFrames > 0)
            {
              [animStr appendFormat: @"0=0;%@=", VENum((double)(fadeInFrames - 1))];
            }
          [animStr appendString: kfAnim];
          if (clip.opacityFadeOutDuration > 0.0 && fadeOutFrames > 0)
            {
              int fadeOutStart = totalFrames - fadeOutFrames;
              [animStr appendFormat: @";%@=%@", VENum((double)fadeOutStart), VENum(clip.opacity)];
            }
        }
      else
        {
          if (clip.opacityFadeInDuration > 0.0 && fadeInFrames > 0)
            {
              [animStr appendFormat: @"0=0;%@=%@",
               VENum((double)(fadeInFrames - 1)), VENum(clip.opacity)];
            }
          else
            {
              [animStr appendFormat: @"0=%@", VENum(clip.opacity)];
            }

          if (clip.opacityFadeOutDuration > 0.0 && fadeOutFrames > 0)
            {
              int fadeOutStart = totalFrames - fadeOutFrames;
              [animStr appendFormat: @";%@=%@;%@=0",
               VENum((double)fadeOutStart), VENum(clip.opacity),
               VENum((double)(totalFrames - 1))];
            }
        }

      mlt_properties_set(bp, "alpha", [animStr UTF8String]);
    }
  return opacityFilter;
}

- (void)rebuildOpacityFilterForClip:(VEClip *)clip
{
  if (clip == nil)
    return;

  NSValue *boxed = _opacityFilterByClipID[clip.uniqueID];
  if (boxed == nil)
    return;
  mlt_filter oldFilter;
  [boxed getValue: &oldFilter];
  if (oldFilter == NULL)
    return;

  mlt_producer producer = NULL;
  NSValue *producerBoxed = _clipProducersByID[clip.uniqueID];
  if (producerBoxed != nil)
    [producerBoxed getValue: &producer];
  if (producer == NULL)
    return;

  /* Detach the old filter. */
  mlt_service_detach((mlt_service) producer, oldFilter);
  mlt_filter_close(oldFilter);

  int inFrame = VEFrameForSeconds(clip.sourceIn, _fps);
  int lengthFrames = MAX(1, VEFrameForSeconds(clip.timelineDuration, _fps));
  mlt_filter newFilter = [self newOpacityFilterForClip: clip
                                               inFrame: inFrame
                                          lengthFrames: lengthFrames];
  if (newFilter)
    {
      mlt_service_attach((mlt_service) producer, newFilter);
      _opacityFilterByClipID[clip.uniqueID] = [NSValue valueWithPointer: newFilter];
    }
  else
    {
      [_opacityFilterByClipID removeObjectForKey: clip.uniqueID];
    }
}

- (void)updateEffectAtIndex:(NSUInteger)index onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  NSMutableArray *effectFilters = _effectFiltersByClipID[clipID];
  if (effectFilters == nil || index >= [effectFilters count])
    return;
  NSValue *boxed = effectFilters[index];
  if ([boxed isKindOfClass: [NSNull class]])
    return;
  mlt_filter filter;
  [boxed getValue: &filter];
  if (filter == NULL)
    return;

  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil || index >= [clip.effects count])
    return;
  VEEffect *effect = clip.effects[index];

  NSString *eid = effect.effectID;
  if ([eid isEqualToString: @"brightness"])
    {
      mlt_properties fp = mlt_filter_properties(filter);
      mlt_properties_set(fp, "level",
          [VENum([effect valueForParameterNamed: @"level"]) UTF8String]);
    }
  else if ([eid isEqualToString: @"contrast"])
    {
      mlt_properties fp = mlt_filter_properties(filter);
      mlt_properties_set(fp, "av.contrast",
          [VEFraction([effect valueForParameterNamed: @"level"]) UTF8String]);
    }
  else if ([eid isEqualToString: @"saturation"])
    {
      mlt_properties fp = mlt_filter_properties(filter);
      mlt_properties_set(fp, "av.saturation",
          [VEFraction([effect valueForParameterNamed: @"level"]) UTF8String]);
    }
  else if ([eid isEqualToString: @"grade"])
    {
      [self applyGrade: effect toFilter: filter];
    }
  else if ([eid isEqualToString: @"mask"])
    {
      [self applyMask: effect toFilter: filter];
    }
  else if ([VEEffectCatalog definitionForEffectID: eid].service != nil)
    {
      [self applyPluginEffect: effect
                   definition: [VEEffectCatalog definitionForEffectID: eid]
                     toFilter: filter];
    }
  else if ([eid isEqualToString: @"temperature"])
    {
      mlt_properties fp = mlt_filter_properties(filter);
      mlt_properties_set(fp, "av.temperature",
          [VENum([effect valueForParameterNamed: @"kelvin"]) UTF8String]);
    }
  else if ([eid isEqualToString: @"exposure"])
    {
      mlt_properties fp = mlt_filter_properties(filter);
      mlt_properties_set(fp, "av.exposure",
          [VENum([effect valueForParameterNamed: @"stops"]) UTF8String]);
    }
  else if ([eid isEqualToString: @"blur"])
    {
      double radiusPx = [effect valueForParameterNamed: @"radius"];
      double percent =
        _width > 0 ? radiusPx * 1000.0 / (double) _width : 0.0;
      mlt_properties fp = mlt_filter_properties(filter);
      mlt_properties_set(fp, "hradius", [VENum(percent) UTF8String]);
      mlt_properties_set(fp, "vradius", [VENum(percent) UTF8String]);
    }
  else if ([eid isEqualToString: @"crop"])
    {
      mlt_properties fp = mlt_filter_properties(filter);
      mlt_properties_set_int(
        fp, "left",
        (int) ([effect valueForParameterNamed: @"left"] * _width / 100.0));
      mlt_properties_set_int(
        fp, "right",
        (int) ([effect valueForParameterNamed: @"right"] * _width / 100.0));
      mlt_properties_set_int(
        fp, "top",
        (int) ([effect valueForParameterNamed: @"top"] * _height / 100.0));
      mlt_properties_set_int(
        fp, "bottom",
        (int) ([effect valueForParameterNamed: @"bottom"] * _height / 100.0));
    }
  else if ([eid isEqualToString: @"resize"])
    {
      double tw = MAX([effect valueForParameterNamed: @"width"], 16.0);
      double th = MAX([effect valueForParameterNamed: @"height"], 16.0);
      double x = (_width - tw) / 2.0;
      double y = (_height - th) / 2.0;
      mlt_properties fp = mlt_filter_properties(filter);
      NSString *rect =
        [NSString stringWithFormat: @"0=%@ %@ %@x%@ 100", VENum(x),
              VENum(y), VENum(tw), VENum(th)];
      mlt_properties_set(fp, "rect", [rect UTF8String]);
    }
  else if ([eid isEqualToString: @"opacity"])
    {
      mlt_properties fp = mlt_filter_properties(filter);
      mlt_properties_set(fp, "alpha",
          [VENum([effect valueForParameterNamed: @"opacity"]) UTF8String]);
    }
}

- (void)updateAudioEffectAtIndex:(NSUInteger)index onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  NSMutableArray *effectFilters = _audioEffectFiltersByClipID[clipID];
  if (effectFilters == nil || index >= [effectFilters count])
    return;
  NSValue *boxed = effectFilters[index];
  if ([boxed isKindOfClass: [NSNull class]])
    return;
  mlt_filter filter;
  [boxed getValue: &filter];
  if (filter == NULL)
    return;

  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil || index >= [clip.audioEffects count])
    return;
  VEAudioEffect *audioEffect = clip.audioEffects[index];

  VEAudioEffectType type = audioEffect.effectType;
  if (type == VEAudioEffectTypeEQ)
    {
      mlt_properties fp = mlt_filter_properties(filter);
      double gainDb = [audioEffect valueForParameterNamed: @"gain"];
      mlt_properties_set(fp, "level", [VENum(pow(10.0, gainDb / 20.0)) UTF8String]);
    }
  else if (type == VEAudioEffectTypeCompressor)
    {
      mlt_properties fp = mlt_filter_properties(filter);
      double threshold = [audioEffect valueForParameterNamed: @"threshold"];
      double ratio = [audioEffect valueForParameterNamed: @"ratio"];
      double attack = [audioEffect valueForParameterNamed: @"attack"];
      double release = [audioEffect valueForParameterNamed: @"release"];
      mlt_properties_set(fp, "thresh", [VENum(threshold) UTF8String]);
      mlt_properties_set(fp, "ratio", [VENum(ratio) UTF8String]);
      mlt_properties_set(fp, "attack", [VENum(attack) UTF8String]);
      mlt_properties_set(fp, "decay", [VENum(release) UTF8String]);
    }
  else if (type == VEAudioEffectTypeReverb)
    {
      mlt_properties fp = mlt_filter_properties(filter);
      double wetDry = [audioEffect valueForParameterNamed: @"wetDry"];
      mlt_properties_set(fp, "wet_level", [VENum(wetDry) UTF8String]);
      mlt_properties_set(fp, "dry_level", [VENum(1.0 - wetDry) UTF8String]);
    }
  else if (type == VEAudioEffectTypeNoiseReduction)
    {
      mlt_properties fp = mlt_filter_properties(filter);
      double strength = [audioEffect valueForParameterNamed: @"strength"];
      mlt_properties_set(fp, "d", [VENum(strength) UTF8String]);
    }
  else if (type == VEAudioEffectTypeNormalize)
    {
      mlt_properties fp = mlt_filter_properties(filter);
      double target = [audioEffect valueForParameterNamed: @"target"];
      mlt_properties_set(fp, "target_loudness", [VENum(target) UTF8String]);
    }
}

/* Another speed is other media at another length, so nothing in the graph
 * can be adjusted for it. */
- (void)updateSpeed:(double)speed onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateFadeIn:(double)fadeIn onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  NSValue *boxed = _fadeInFilterByClipID[clipID];
  if (boxed == nil)
    return;
  mlt_filter fadeFilter;
  [boxed getValue: &fadeFilter];
  if (fadeFilter == NULL)
    return;

  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil)
    return;

  mlt_properties fp = mlt_filter_properties(fadeFilter);
  if (fadeIn > 0.0)
    {
      int fadeFrames = MAX(2, VEFrameForSeconds(fadeIn, _fps));
      mlt_properties_set(fp, "level",
          [[NSString stringWithFormat: @"0=0;%@=1",
                VENum((double) (fadeFrames - 1))] UTF8String]);
      mlt_filter_set_in_and_out(fadeFilter, 0, fadeFrames - 1);
    }
  else
    {
      mlt_filter_set_in_and_out(fadeFilter, 0, 0);
    }
}

- (void)updateFadeOut:(double)fadeOut onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  NSValue *boxed = _fadeOutFilterByClipID[clipID];
  if (boxed == nil)
    return;
  mlt_filter fadeFilter;
  [boxed getValue: &fadeFilter];
  if (fadeFilter == NULL)
    return;

  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil)
    return;

  int totalFrames =
    MAX(1, VEFrameForSeconds(clip.timelineDuration, _fps));
  mlt_properties fp = mlt_filter_properties(fadeFilter);
  if (fadeOut > 0.0)
    {
      int fadeFrames = MAX(2, VEFrameForSeconds(fadeOut, _fps));
      int fadeStart = totalFrames - fadeFrames;
      mlt_properties_set(fp, "level",
          [[NSString stringWithFormat: @"0=1;%@=0",
                VENum((double) (fadeFrames - 1))] UTF8String]);
      mlt_filter_set_in_and_out(fadeFilter, fadeStart, totalFrames - 1);
    }
  else
    {
      mlt_filter_set_in_and_out(fadeFilter, 0, 0);
    }
}

- (void)updateOpacityFadeIn:(double)fadeIn onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil)
    return;

  clip.opacityFadeInDuration = fadeIn;
  [self rebuildOpacityFilterForClip: clip];
}

- (void)updateOpacityFadeOut:(double)fadeOut onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil)
    return;

  clip.opacityFadeOutDuration = fadeOut;
  [self rebuildOpacityFilterForClip: clip];
}

- (void)updateAutoMotionPreset:(VEAutoMotionPreset)preset
                   onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil)
    return;

  clip.autoMotionPreset = preset;

  if (preset == VEAutoMotionPresetNone)
    {
      /* Clear motion keyframes when preset is cleared */
      [clip.positionXKeyframes removeValueAtTime: 0];
      [clip.positionYKeyframes removeValueAtTime: 0];
      [clip.scaleKeyframes removeValueAtTime: 0];
    }
  else
    {
      /* Generate keyframes for the preset */
      const double kShiftFraction = 0.1;
      const double kZoomAmount = 0.2;
      double duration = clip.timelineDuration;

      double startScale, endScale;
      double startDx, endDx;
      double startDy, endDy;

      switch (preset)
        {
          case VEAutoMotionPresetSlowZoomIn:
            startScale = 1.0;
            endScale = 1.0 + kZoomAmount;
            startDx = 0.0;
            endDx = 0.0;
            startDy = 0.0;
            endDy = 0.0;
            break;

          case VEAutoMotionPresetSlowZoomOut:
            startScale = 1.0 + kZoomAmount;
            endScale = 1.0;
            startDx = 0.0;
            endDx = 0.0;
            startDy = 0.0;
            endDy = 0.0;
            break;

          case VEAutoMotionPresetPanLeft:
            startScale = 1.0;
            endScale = 1.0;
            startDx = kShiftFraction * _width;
            endDx = -kShiftFraction * _width;
            startDy = 0.0;
            endDy = 0.0;
            break;

          case VEAutoMotionPresetPanRight:
            startScale = 1.0;
            endScale = 1.0;
            startDx = -kShiftFraction * _width;
            endDx = kShiftFraction * _width;
            startDy = 0.0;
            endDy = 0.0;
            break;

          case VEAutoMotionPresetPanAndZoom:
            startScale = 1.0;
            endScale = 1.0 + kZoomAmount;
            startDx = kShiftFraction * _width;
            endDx = -kShiftFraction * _width;
            startDy = 0.0;
            endDy = 0.0;
            break;

          default:
            return;
        }

      /* Set keyframes at start and end of clip duration */
      [clip.positionXKeyframes setValue: startDx atTime: 0.0];
      [clip.positionYKeyframes setValue: startDy atTime: 0.0];
      [clip.scaleKeyframes setValue: startScale atTime: 0.0];

      /* Use timelineDuration - epsilon to set end keyframe, avoiding clamp
       * at exactly timelineDuration which would blend to first value. */
      double endTime = duration > 0.01 ? duration - 0.01 : duration;
      [clip.positionXKeyframes setValue: endDx atTime: endTime];
      [clip.positionYKeyframes setValue: endDy atTime: endTime];
      [clip.scaleKeyframes setValue: endScale atTime: endTime];
    }

  /* Note: caller (InspectorController) triggers re-sync by calling
   * renderAtPosition: on the viewer controller, which re-builds the
   * graph via synchronizeWithProject:. */
}

- (void)updateDuckingOnClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil)
    return;

  /* Ducking volume filters are built during graph construction in
   * -attachFiltersToProducer: via -duckingVolumeAnimationForBackgroundClip:.
   * When ducking changes, the inspector calls renderAtPosition: which
   * triggers synchronizeWithProject: to rebuild the graph with updated
   * ducking animations. No filter update needed here. */
  (void)clip;
}

- (void)updateFlipHorizontal:(BOOL)flip onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil)
    return;

  clip.flipHorizontal = flip;

  NSValue *boxed = _transformFilterByClipID[clipID];
  if (boxed != nil)
    {
      mlt_filter transform;
      [boxed getValue: &transform];
      if (transform != NULL)
        {
          mlt_properties fp = mlt_filter_properties(transform);
          if (flip)
            mlt_properties_set(fp, "flip", "horizontal");
          else
            mlt_properties_set(fp, "flip", "");
        }
    }
}

- (void)updateFlipVertical:(BOOL)flip onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil)
    return;

  clip.flipVertical = flip;

  NSValue *boxed = _transformFilterByClipID[clipID];
  if (boxed != nil)
    {
      mlt_filter transform;
      [boxed getValue: &transform];
      if (transform != NULL)
        {
          mlt_properties fp = mlt_filter_properties(transform);
          if (flip)
            mlt_properties_set(fp, "flop", "vertical");
          else
            mlt_properties_set(fp, "flop", "");
        }
    }
}

- (void)updateRotationDegrees:(double)degrees onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil)
    return;

  clip.rotationDegrees = degrees;

  NSValue *boxed = _transformFilterByClipID[clipID];
  if (boxed != nil)
    {
      mlt_filter transform;
      [boxed getValue: &transform];
      if (transform != NULL)
        {
          mlt_properties fp = mlt_filter_properties(transform);
          double radians = degrees * M_PI / 180.0;
          mlt_properties_set(fp, "rotate", VENum(radians).UTF8String);
        }
    }
}

- (void)updateBlendMode:(VEBlendMode)blendMode onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  VEClip *clip = [_project.timeline clipWithID: clipID];
  if (clip == nil)
    return;

  clip.blendMode = blendMode;
}

- (void)updateAudioGain:(double)gain onClipWithID:(NSString *)clipID
{
  [self invalidateFrameCache];
  NSValue *boxed = _gainFilterByClipID[clipID];
  if (boxed == nil)
    return;
  mlt_filter gainFilter;
  [boxed getValue: &gainFilter];
  if (gainFilter == NULL)
    return;
  mlt_properties gp = mlt_filter_properties(gainFilter);
  mlt_properties_set(gp, "gain", [VENum(gain) UTF8String]);
}

#pragma mark - Audio playback

/* SDL2 resolves to the platform's own native audio system (ALSA or
 * PulseAudio on Linux, sndio or OSS on the BSDs) without us naming any of
 * them, so it goes first; the plain SDL1.2 and RtAudio consumers are
 * fallbacks for a build that lacks it. Tried in order, first one that
 * opens wins.
 *
 * VE_AUDIO_OUTPUT_DEVICE=none turns this off: an automated test that
 * presses Play would otherwise open the machine's real sound card every
 * time it runs, unattended, which is not this process's device to take.
 * The end-to-end scripts set it; a real launch of the application never
 * does, so playback there is unaffected. */
- (NSArray<NSString *> *)audioConsumerCandidateNames
{
  const char *forced = getenv("VE_AUDIO_OUTPUT_DEVICE");
  if (forced != NULL && strcmp(forced, "none") == 0)
    return @[];
  return @[ @"sdl2_audio", @"sdl_audio", @"rtaudio" ];
}

- (BOOL)startAudioPlaybackAtTime:(double)seconds
{
  if (_project == nil)
    return NO;

  if (_audioEngine == nil)
    _audioEngine = [[VEMLTEngine alloc] init];
  NSError *error = nil;
  if (![_audioEngine synchronizeWithProject: _project error: &error])
    {
      NSLog(@"[VEMediaEngine] WARNING: audio playback graph did not build "
            @"(%@); staying silent", error.localizedDescription);
      return NO;
    }
  if (_audioEngine->_tractor == NULL)
    return NO;

  /* A fresh press of Play restarts cleanly rather than layering a second
   * stream over a first one still winding down. */
  [self stopAudioPlayback];

  mlt_consumer consumer = NULL;
  for (NSString *name in [self audioConsumerCandidateNames])
    {
      consumer = mlt_factory_consumer(_audioEngine->_profile,
                                      name.UTF8String, NULL);
      if (consumer != NULL)
        break;
    }
  if (consumer == NULL)
    {
      NSLog(@"[VEMediaEngine] WARNING: no audio output service is "
            @"available; playback stays silent");
      return NO;
    }

  mlt_properties cp = mlt_consumer_properties(consumer);
  /* The picture is drawn by renderFrameAtTime: on its own timer; this
   * consumer exists only to move sound. */
  mlt_properties_set_int(cp, "video_off", 1);
  mlt_properties_set_int(cp, "real_time", 1);
  /* sdl2_audio's own ring buffer is 2048 samples (about 43ms at 48kHz)
   * by default, which an ALSA underrun ("snd_pcm_recover") was seen
   * against on real hardware whose audio runs through a DSP (SOF) with
   * more scheduling jitter than a plain sound card. A film playing back
   * has no reason to need low latency the way live monitoring would, so
   * the buffer is doubled instead of chased frame by frame. */
  mlt_properties_set_int(cp, "audio_buffer", 4096);

  int frame = VEFrameForSeconds(seconds, _audioEngine->_fps);
  mlt_producer_seek(MLT_TRACTOR_PRODUCER(_audioEngine->_tractor), frame);

  if (mlt_consumer_connect(consumer,
                           MLT_TRACTOR_SERVICE(_audioEngine->_tractor)) != 0
      || mlt_consumer_start(consumer) != 0)
    {
      NSLog(@"[VEMediaEngine] WARNING: the audio device would not open; "
            @"playback stays silent");
      mlt_consumer_close(consumer);
      return NO;
    }

  _audioConsumer = consumer;
  return YES;
}

- (void)stopAudioPlayback
{
  if (_audioConsumer == NULL)
    return;
  mlt_consumer_stop(_audioConsumer);
  mlt_consumer_close(_audioConsumer);
  _audioConsumer = NULL;
}

@end
