/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMLTEngine.h"

#import <fftw3.h>
#import <math.h>
#import "VESubtitleFile.h"
#import "VEClickRings.h"
#import "VEClipFilters.h"
#import "VEInputEvents.h"
#import "VEMediaPool.h"
#import "VEPictureFile.h"
#import "VEHexColor.h"
#import "VESubtitle.h"
#import "VETitleRenderer.h"

#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEMLTRuntime.h"
#import "VEProject.h"
#import "VETrack.h"
#import "VEProxyManager.h"
#import "VETitleCache.h"
#import "VEVoiceCache.h"

#include <framework/mlt.h>
#include <locale.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

@interface VEMLTEngine ()
@property (nonatomic, readwrite, retain) NSError *graphError;
@property (nonatomic, readwrite, retain) NSError *soundError;
@end

@implementation VEMLTEngine
{
  VEProject *_project;

  /* The project was edited since the graph was built. */
  BOOL _graphIsStale;

  /* Owned MLT handles, all recreated per synchronize and released in
   * -destroyGraph; kept explicitly so nothing leaks even when a later
   * build step fails midway. Filters and transitions belong to what they
   * are attached to. */
  mlt_profile _profile;
  mlt_tractor _tractor;
  mlt_producer _backgroundProducer;
  NSMutableArray<NSValue *> *_clipProducers;
  NSMutableArray<NSValue *> *_playlists;
  /* Pairs of what a playlist plays and the playlist, which listens to it
   * and does not stop when it is closed. */
  NSMutableArray<NSArray<NSValue *> *> *_listeners;

  /* The files of the film, kept from one graph to the next. */
  VEMediaPool *_media;

  /* What cannot be shown because its file is gone or unreadable. */
  NSMutableArray<NSString *> *_clipsWithoutMedia;
  NSMutableArray<NSString *> *_missingFiles;
  /* The files of the film, and whether they were there for this graph. */
  NSMutableDictionary<NSString *, NSNumber *> *_filesThere;
  NSTimeInterval _filesLookedAt;

  double _fps;
  int _width;
  int _height;
  double _pixelScale;
  double _durationSeconds;
  NSSize _previewSize;
  mlt_properties _shown;   // the scale of the picture being drawn

  /* What the graph reads from files that the engine writes: pictures of
   * titles by their payload, wipe maps by their transition, and the
   * subtitles. Pictures are kept while a title looks the same. */
  NSString *_filesDirectory;
  NSMutableDictionary<NSString *, NSString *> *_titlePictures;   // by VETitleKey()
  NSMutableSet<NSString *> *_titlesInUse;
  NSMutableDictionary<NSString *, NSString *> *_lumaMaps;
  NSString *_subtitleFilePath;

  /* Real audio-out playback runs its own consumer against its own,
   * independent copy of the timeline: MLT's real-time consumer thread
   * pulls frames forward on its own schedule, and letting it seek the
   * SAME tractor the picture polls from would have the two racing to
   * reposition one shared producer from two threads. A whole second
   * VEMLTEngine, synchronized against the same project, keeps them out
   * of each other's way at the cost of one extra graph build per press
   * of Play. */
  VEMLTEngine *_audioEngine;
  /* An engine for the sound shows nothing, so it needs no titles and no
   * layers. */
  VEMediaPurpose _purpose;
  mlt_consumer _audioConsumer;
  double _playbackVolume;

  /* Pictures made for the viewer by frame number, the one used last at
   * the end of the order; emptied by everything that changes the film or
   * the size of its pictures. */
  NSMutableDictionary<NSNumber *, NSImage *> *_frameCache;
  NSMutableArray<NSNumber *> *_frameCacheOrder;
  NSUInteger _frameCacheBytes;
  int _lastFrame;
}

/* About two seconds of full-size preview pictures, many more of the
 * small ones a narrow viewer asks for. */
static const NSUInteger kVEFrameCacheByteLimit = 96 * 1024 * 1024;

static NSError *VEEngineError(VEMediaEngineError code, NSString *message)
{
  return [NSError errorWithDomain: VEMediaEngineErrorDomain
                             code: code
                         userInfo: @{ NSLocalizedDescriptionKey: message }];
}

static NSError *VEMissingServiceError(NSString *service)
{
  return VEEngineError(VEMediaEngineErrorServiceUnavailable,
    [NSString stringWithFormat:
      _(@"The media engine on this system lacks \"%@\", which this film "
        @"needs."), service]);
}

- (instancetype)init
{
  self = [super init];
  if (self)
    {
      _playbackVolume = 1.0;
      _clipProducers = [[NSMutableArray alloc] init];
      _playlists = [[NSMutableArray alloc] init];
      _listeners = [[NSMutableArray alloc] init];
      _clipsWithoutMedia = [[NSMutableArray alloc] init];
      _missingFiles = [[NSMutableArray alloc] init];
      _filesThere = [[NSMutableDictionary alloc] init];
      _titlePictures = [[NSMutableDictionary alloc] init];
      _titlesInUse = [[NSMutableSet alloc] init];
      _lumaMaps = [[NSMutableDictionary alloc] init];
      _frameCache = [[NSMutableDictionary alloc] init];
      _frameCacheOrder = [[NSMutableArray alloc] init];
      _pixelScale = 1.0;
      _previewSize = NSMakeSize(320, 240);
      _shown = mlt_properties_new();
      mlt_properties_set_double(_shown, "scale", 1.0);
      VEMLTEnsureRuntime();
    }
  return self;
}

- (void)dealloc
{
  [self stopAudioPlayback];
  [_audioEngine release];
  [_graphError release];
  [_soundError release];
  [self destroyGraph];
  [_media release];
  if (_profile)
    mlt_profile_close(_profile);
  if (_filesDirectory != nil)
    [[NSFileManager defaultManager] removeItemAtPath: _filesDirectory
                                               error: NULL];
  [_filesDirectory release];
  [_subtitleFilePath release];
  [_clipsWithoutMedia release];
  [_missingFiles release];
  [_filesThere release];
  [_titlePictures release];
  [_titlesInUse release];
  [_lumaMaps release];
  [_clipProducers release];
  [_playlists release];
  [_listeners release];
  [_frameCache release];
  [_frameCacheOrder release];
  [_project release];
  mlt_properties_close(_shown);
  [super dealloc];
}

#pragma mark - Graph ownership

- (void)destroyGraph
{
  for (NSArray<NSValue *> *pair in _listeners)
    mlt_events_disconnect((mlt_properties)[pair[0] pointerValue],
                          [pair[1] pointerValue]);
  [_listeners removeAllObjects];

  [_media forgetUses];

  /* The tractor goes first, with the transitions planted in it. */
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
  for (NSValue *boxed in [_playlists reverseObjectEnumerator])
    mlt_playlist_close([boxed pointerValue]);
  [_playlists removeAllObjects];
  for (NSValue *boxed in _clipProducers)
    mlt_producer_close([boxed pointerValue]);
  [_clipProducers removeAllObjects];
  [_titlesInUse removeAllObjects];
  [_clipsWithoutMedia removeAllObjects];
  [_missingFiles removeAllObjects];
  [_filesThere removeAllObjects];
  [self invalidateFrameCache];
  _durationSeconds = 0.0;
}

/* A new empty playlist, which lives as long as the graph. */
- (mlt_playlist)playlist:(NSError **)error
{
  mlt_playlist playlist = mlt_playlist_new(_profile);
  if (playlist == NULL)
    {
      if (error)
        *error = VEMissingServiceError(@"playlist");
      return NULL;
    }
  [_playlists addObject: [NSValue valueWithPointer: playlist]];
  return playlist;
}

- (void)notePlaylist:(mlt_playlist)playlist plays:(mlt_producer)producer
{
  mlt_producer parent = mlt_producer_cut_parent(producer);
  [_listeners addObject: @[
    [NSValue valueWithPointer: MLT_PRODUCER_PROPERTIES(parent)],
    [NSValue valueWithPointer: playlist] ]];
}

/* The film counts the squares of a mosaic in pixels of the picture that the
 * filter gets, which is the clip's as large as it is in the film, but never
 * larger than its media. A smaller picture for the viewer needs smaller
 * squares to show what the film will. */
static double VESquaresShown(mlt_frame frame, mlt_properties filter,
                             int height)
{
  mlt_properties shown = mlt_properties_get_data(filter, "_shown", NULL);
  double scale = mlt_properties_get_double(shown, "scale");
  int media = mlt_properties_get_int(MLT_FRAME_PROPERTIES(frame),
                                     "meta.media.height");
  int original = mlt_properties_get_int(filter, "_media_height");
  double inFilm = height / scale;
  if (original > 0 && (inFilm > original || (height == media
                                             && media < original)))
    inFilm = original;   // a proxy stands in for it
  else if (original <= 0 && media > 0 && inFilm > media)
    inFilm = media;
  return height / inFilm;
}

/* The filter reads its place again for every picture, so it gets the one
 * for the size that is asked for. */
static int VEGetImageObscured(mlt_frame frame, uint8_t **image,
                              mlt_image_format *format, int *width,
                              int *height, int writable)
{
  mlt_filter filter = mlt_frame_pop_service(frame);
  mlt_get_image render = mlt_frame_pop_service(frame);
  mlt_properties p = MLT_FILTER_PROPERTIES(filter);
  mlt_profile profile = mlt_service_profile(MLT_FILTER_SERVICE(filter));
  VEMosaicArea area = {
    mlt_properties_get_double(p, "_left"),
    mlt_properties_get_double(p, "_top"),
    mlt_properties_get_double(p, "_right"),
    mlt_properties_get_double(p, "_bottom"),
    mlt_properties_get_double(p, "_block") * VESquaresShown(frame, p, *height)
  };
  char place[200];
  VEMosaicGeometry(place, sizeof(place), area, profile->width,
                   profile->height, *width, *height);
  mlt_properties_set(p, "start", place);
  mlt_properties_set(p, "end", place);
  mlt_frame_push_service(frame, filter);
  return render(frame, image, format, width, height, writable);
}

/* The filter puts itself and its function on the frame; ours goes in
 * between. */
static mlt_frame VEObscureInScale(mlt_filter filter, mlt_frame frame)
{
  mlt_frame (*process)(mlt_filter, mlt_frame) =
    mlt_properties_get_data(MLT_FILTER_PROPERTIES(filter), "_process", NULL);
  frame = process(filter, frame);
  mlt_get_image render = mlt_frame_pop_get_image(frame);
  mlt_frame_pop_service(frame);
  mlt_frame_push_service(frame, render);
  mlt_frame_push_service(frame, filter);
  mlt_frame_push_get_image(frame, VEGetImageObscured);
  return frame;
}

/* MLT's own service for a filter; nothing is left out because it is
 * missing. */
- (mlt_filter)attach:(VEFilterSpec *)spec
                  to:(mlt_service)service
               error:(NSError **)error
{
  mlt_filter filter =
    mlt_factory_filter(_profile, spec.service.UTF8String, NULL);
  if (filter == NULL)
    {
      if (error)
        *error = VEMissingServiceError(spec.service);
      return NULL;
    }
  mlt_properties properties = MLT_FILTER_PROPERTIES(filter);
  for (NSString *name in spec.settings)
    mlt_properties_set(properties, name.UTF8String,
                       [spec.settings[name] UTF8String]);
  /* The film that is exported is rendered by melt, with MLT's own. */
  if ([spec.service isEqualToString: @"obscure"]
      && _purpose != VEMediaForExport)
    {
      mlt_properties_inc_ref(_shown);
      mlt_properties_set_data(properties, "_shown", _shown, 0,
                              (mlt_destructor)mlt_properties_close, NULL);
      mlt_properties_set_data(properties, "_process", (void *)filter->process,
                              0, NULL, NULL);
      filter->process = VEObscureInScale;
    }
  mlt_service_attach(service, filter);
  mlt_filter_close(filter);   // the service keeps its own reference
  return filter;
}

- (BOOL)attachAll:(NSArray<VEFilterSpec *> *)specs
               to:(mlt_service)service
            error:(NSError **)error
{
  for (VEFilterSpec *spec in specs)
    if ([self attach: spec to: service error: error] == NULL)
      return NO;
  return YES;
}

#pragma mark - Files

- (NSString *)pathForNewFile:(NSString *)name
{
  NSFileManager *fm = [NSFileManager defaultManager];
  if (_filesDirectory == nil)
    _filesDirectory = [[NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"%@%d-%@", VEGraphFilesPrefix, getpid(),
                [[NSUUID UUID] UUIDString]]] copy];
  [fm createDirectoryAtPath: _filesDirectory
      withIntermediateDirectories: YES attributes: nil error: NULL];
  return [_filesDirectory stringByAppendingPathComponent: name];
}

/* Named after what is in them: the filter reads a file only once, and an
 * edit that changes no ring needs no new one. */
- (NSDictionary<NSNumber *, NSString *> *)clickRingsOfClip:(VEClip *)clip
{
  NSMutableDictionary *paths = [NSMutableDictionary dictionary];
  for (NSUInteger i = 0; i < [clip.effects count]; i++)
    {
      VEEffect *effect = clip.effects[i];
      if (![effect.effectID isEqualToString: @"clicks"])
        continue;
      NSString *script = [VEClickRings scriptForClip: clip
        events: [VEInputEvents eventsWithContentsOfFile: effect.filePath]
        effect: effect];
      if (script == nil)
        continue;
      NSString *path = [self pathForNewFile: [NSString stringWithFormat:
        @"clicks-%@.ass", [[[script dataUsingEncoding:
                                        NSUTF8StringEncoding] md5Digest]
                                        hexadecimalRepresentation]]];
      if (![[NSFileManager defaultManager] fileExistsAtPath: path]
          && ![script writeToFile: path atomically: YES
                         encoding: NSUTF8StringEncoding error: NULL])
        [NSException raise: NSGenericException
                    format: @"Cannot write %@", path];
      paths[@(i)] = path;
    }
  return paths;
}

- (void)removeUnusedTitles
{
  for (NSString *key in [_titlePictures allKeys])
    if (![_titlesInUse containsObject: key])
      {
        [[NSFileManager defaultManager] removeItemAtPath: _titlePictures[key]
                                                   error: NULL];
        [_titlePictures removeObjectForKey: key];
      }
}

/* What a title is found by. The payload itself would be a bad key: the hash
 * of a dictionary is its number of entries, so all titles of a film would
 * be compared with each other. The length before each value keeps values
 * apart whatever is typed in them. */
static NSString *VETitleKey(id value)
{
  if (![value isKindOfClass: [NSDictionary class]])
    return [value description];
  NSMutableString *key = [NSMutableString string];
  for (NSString *name in
       [[value allKeys] sortedArrayUsingSelector: @selector(compare:)])
    {
      NSString *text = VETitleKey(value[name]);
      [key appendFormat: @"%@=%lu:%@;", name,
           (unsigned long)[text length], text];
    }
  return key;
}

#pragma mark - Profile

/* 23.976, 29.97 and 59.94 are short for a whole number over 1.001. */
static void VEFractionOfFrameRate(double fps, int *num, int *den)
{
  double whole = round(fps * 1.001);
  if (fabs(fps - whole / 1.001) < 0.001)
    {
      *num = (int) whole * 1000;
      *den = 1001;
      return;
    }
  *num = (int) llround(fps * 1000.0);
  *den = 1000;
  while (*num % 2 == 0 && *den % 2 == 0 && *num > 0)
    {
      *num /= 2;
      *den /= 2;
    }
}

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

  int num, den;
  VEFractionOfFrameRate(settings.fps, &num, &den);
  BOOL matches = NO;
  if (_profile)
    {
      matches = _profile->frame_rate_num == num &&
                _profile->frame_rate_den == den &&
                _profile->width == settings.width &&
                _profile->height == settings.height;
    }
  if (matches)
    return YES; /* _fps/_width/_height were set when _profile was built */

  /* Opened media belongs to the profile it was opened for. */
  [self destroyGraph];
  [_media release];
  _media = nil;
  [self removeUnusedTitles];   // drawn for the old frame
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

/* Draws a title on the main thread, also for an engine of another thread,
 * which then does the rest itself: one title for each turn of the main run
 * loop, so that a film with hundreds of them does not hold it up. The order
 * has the payload, and gets the picture. */
- (void)drawOrderedTitle:(NSMutableDictionary *)order
{
  if (![NSThread isMainThread])
    {
      [self performSelectorOnMainThread: _cmd withObject: order
                          waitUntilDone: YES];
      return;
    }
  /* Without an application the backend cannot set up, and drawing hangs. */
  if (NSApp == nil)
    [NSApplication sharedApplication];
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSDictionary *payload = order[@"payload"];
  NSImage *canvas =
    [VETitleRenderer imageForTitlePayload: payload
                                frameSize:
      [VEClipFilters sizeOfTitlePayload: payload format: [self filmFormat]]
                               pixelScale: _pixelScale];
  NSData *picture = [canvas TIFFRepresentation];
  if (picture != nil)
    order[@"picture"] = picture;
  [pool release];
}

/* It takes a picture of the size of the frame five times over, which with
 * fifty titles would be 2 GB if they stayed until the event is over. */
- (NSData *)newPNGOfTitle:(NSDictionary *)payload
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSMutableDictionary *order =
    [NSMutableDictionary dictionaryWithObject: payload forKey: @"payload"];
  [self drawOrderedTitle: order];
  NSBitmapImageRep *rep = order[@"picture"] == nil ? nil
    : [NSBitmapImageRep imageRepWithData: order[@"picture"]];
  NSData *png = rep == nil ? nil : [[VEPictureFile PNGOfBitmap: rep] retain];
  [pool release];
  return png;
}

/* Renders a title payload into a transparent PNG sized to the profile so
 * qtblend can composite it full-frame (PLAN decision 6), or as high as its
 * text when that rolls through the frame. */
- (NSString *)renderTitlePNG:(NSDictionary *)payload error:(NSError **)error
{
  if (payload == nil)
    payload = @{};
  NSString *key = VETitleKey(payload);
  [_titlesInUse addObject: key];
  if (_titlePictures[key] != nil)
    return _titlePictures[key];

  /* A picture that was drawn before, for this film or another or for an
   * earlier run, is not drawn again. The file is the engine's own either
   * way. */
  NSString *path = [self pathForNewFile:
    [NSString stringWithFormat: @"title-%@.png", [NSUUID UUID].UUIDString]];
  NSString *name = [VETitleCache nameForTitleKey: key
                                         payload: payload
                                           width: _width
                                          height: _height
                                      pixelScale: _pixelScale];
  if (![VETitleCache putPictureNamed: name atPath: path])
    {
      NSData *png = [[self newPNGOfTitle: payload] autorelease];
      if (png == nil)
        {
          if (error)
            *error = VEEngineError(VEMediaEngineErrorRenderFailed,
                                   _(@"The title graphic could not be rendered."));
          return nil;
        }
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
      [VETitleCache keepPictureAtPath: path named: name];
    }
  _titlePictures[key] = path;
  return path;
}

#pragma mark - Clips

- (void)noteClip:(VEClip *)clip withoutFile:(NSString *)name
{
  if (![_clipsWithoutMedia containsObject: clip.uniqueID])
    [_clipsWithoutMedia addObject: clip.uniqueID];
  if (![_missingFiles containsObject: name])
    [_missingFiles addObject: name];
}

/* What stands in the film for media that cannot be shown: its name, or
 * nothing where only its sound was used. */
- (mlt_producer)placeholderForClip:(VEClip *)clip
                           onTrack:(VETrack *)track
                      lengthFrames:(int)lengthFrames
                             error:(NSError **)error
{
  VEMediaAsset *asset = [_project assetWithID: clip.assetID];
  NSString *name = [asset.fileURL.path lastPathComponent];
  if ([name length] == 0)
    name = asset.name ?: _(@"unknown media");
  [self noteClip: clip withoutFile: name];

  mlt_producer producer;
  if (track.mediaType != VETrackMediaTypeVideo)
    producer = mlt_factory_producer(_profile, "color", "#ff000000");
  else
    {
      NSString *shown = name;
      if ([shown length] > 32)
        shown = [NSString stringWithFormat: @"%@...%@",
                          [shown substringToIndex: 16],
                          [shown substringFromIndex: [shown length] - 13]];
      NSString *png = [self renderTitlePNG: @{
          VETitleTextKey: [NSString stringWithFormat: @"%@\n%@",
                                      _(@"Media not found"), shown],
          VETitleFontSizeKey: @(_width / 24.0 / _pixelScale),
          VETitleColorHexKey: @"#FFFFFF",
          VETitleBackgroundColorHexKey: @"#7A2E2E",
          VETitleAlignmentKey: @"center" }
                                     error: error];
      if (png == nil)
        return NULL;
      producer =
        mlt_factory_producer(_profile, NULL, [png fileSystemRepresentation]);
    }
  if (producer == NULL)
    {
      if (error)
        *error = VEMissingServiceError(@"color");
      return NULL;
    }
  mlt_properties_set_int(MLT_PRODUCER_PROPERTIES(producer), "length",
                         lengthFrames);
  mlt_producer_set_in_and_out(producer, 0, lengthFrames - 1);
  [_clipProducers addObject: [NSValue valueWithPointer: producer]];
  return producer;
}

/* MLT's name for how a clip plays its media, or nil for as it is. */
- (NSString *)serviceForClip:(VEClip *)clip
{
  if (clip.isTitleClip)
    return nil;
  /* A freeze frame repeats one picture; speed and direction mean nothing
   * to it. */
  if (clip.isFrozen)
    return @"hold";
  return clip.isReversed || fabs(clip.speed - 1.0) > 1e-9 ? @"timewarp" : nil;
}

/* The part of a file that a clip shows, in the film's frames, or NULL when
 * the file cannot be read. The asset is what is known about the file; nil
 * for one that is not the media itself, such as a title or a voice. */
- (mlt_producer)openFile:(NSString *)resource
                  ofClip:(VEClip *)clip
                   asset:(VEMediaAsset *)asset
            lengthFrames:(int)lengthFrames
{
  NSString *service = [self serviceForClip: clip];
  BOOL frozen = [service isEqualToString: @"hold"];
  BOOL warped = [service isEqualToString: @"timewarp"];
  double speed = warped && fabs(clip.speed - 1.0) > 1e-9 ? clip.speed : 1.0;
  /* Backwards playback is a negative timewarp speed. */
  BOOL reversed = warped && clip.isReversed;

  int first = VEFrameForSeconds(clip.timelineStart, _fps);
  VEMediaUse use = { first, first + lengthFrames, clip.sourceIn,
                     reversed || frozen ? -1.0 : clip.sourceOut };
  mlt_producer producer = NULL;
  if (warped)
    {
      /* timewarp resource syntax is "[speed:]resource"; a negative speed
       * plays the source backwards. It is opened through the loader like
       * any other media: what fits the picture into the frame and brings
       * the sound to the film's sample rate is added there, and warped
       * media needs both as much as any other. At normal speed there is
       * no pitch to keep, and what keeps it takes a moment to start,
       * which is heard at a cut. */
      NSString *warpResource =
        [NSString stringWithFormat: @"%@:%@:%@", service,
                  VENum(reversed ? -speed : speed), resource];
      producer = [_media newCutOfService: nil
                                resource: warpResource
                              properties: @{
                                @"warp_pitch":
                                  @(clip.keepsPitch && speed != 1.0 ? 1 : 0) }
                                   asset: nil
                                     use: use];
    }
  else if (frozen)
    producer = [_media newCutOfService: service
                              resource: resource
                            properties: @{
                              @"frame": @(VEFrameForSeconds(clip.sourceIn, _fps)),
                              @"length": @(lengthFrames),
                              @"out": @(lengthFrames - 1) }
                                 asset: nil
                                   use: use];
  else
    producer = [_media newCutOfService: nil resource: resource properties: nil
                                 asset: asset use: use];
  if (producer == NULL)
    return NULL;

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
  mlt_producer_set_in_and_out(producer, inFrame,
                              inFrame + lengthFrames - 1);
  return producer;
}

/* The file with the clip's sound as Enhance Voice made it, or nil for the
 * sound of the media itself. */
- (NSString *)voiceOfClip:(VEClip *)clip
{
  return [[VEVoiceCache sharedCache] pathOfRequest:
    [VEVoiceRequest requestForClip: clip inProject: _project]];
}

/* The part of its media that a clip shows, in the film's frames. */
- (mlt_producer)mediaOfClip:(VEClip *)clip
                     onTrack:(VETrack *)track
                lengthFrames:(int)lengthFrames
                       error:(NSError **)error
{
  NSString *resource = nil;
  NSString *voice = nil;
  BOOL isVoice = NO;
  if (clip.isTitleClip && _purpose == VEMediaForSound)
    resource = @"color:#00000000";
  else if (clip.isTitleClip)
    {
      NSString *png = [self renderTitlePNG: [VEClipFilters titlePayloadToDraw: clip]
                                   error: error];
      if (!png)
        return NULL;
      resource = png;
    }
  else
    {
      VEMediaAsset *asset = [_project assetWithID: clip.assetID];
      /* Pictures of a file that is gone would open and show nothing. */
      BOOL there = [[NSFileManager defaultManager]
        isReadableFileAtPath: asset.fileURL.path ?: @""];
      if (asset.fileURL.path != nil)
        _filesThere[asset.fileURL.path] = @(there);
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
      /* A proxy shows the clip, but it cannot be exported. */
      if (!there && ([resource length] == 0
                     || [resource isEqualToString: asset.fileURL.path]))
        return [self placeholderForClip: clip onTrack: track
                           lengthFrames: lengthFrames error: error];
      if (!there)
        [self noteClip: clip
           withoutFile: [asset.fileURL.path lastPathComponent]
                          ?: _(@"unknown media")];
      voice = [self voiceOfClip: clip];
      if (voice != nil && track.mediaType != VETrackMediaTypeVideo)
        {
          resource = voice;
          voice = nil;
          isVoice = YES;
        }
    }

  mlt_producer producer =
    [self openFile: resource ofClip: clip
             asset: clip.isTitleClip || isVoice ? nil
               : [_project assetWithID: clip.assetID]
      lengthFrames: lengthFrames];
  /* The file is there and nothing can read it. */
  if (!producer && clip.isTitleClip)
    {
      if (error)
        *error = VEEngineError(VEMediaEngineErrorRenderFailed,
                               _(@"The title graphic could not be rendered."));
      return NULL;
    }
  NSString *service = [self serviceForClip: clip];
  if (!producer && service != nil
      && !mlt_properties_exists(
           mlt_repository_producers(mlt_factory_repository()),
           [service UTF8String]))
    {
      if (error)
        *error = VEMissingServiceError(service);
      return NULL;
    }
  if (!producer)
    return [self placeholderForClip: clip onTrack: track
                       lengthFrames: lengthFrames error: error];
  [_clipProducers addObject: [NSValue valueWithPointer: producer]];
  return voice == nil ? producer
    : [self newMedia: producer withVoice: voice ofClip: clip error: error];
}

/* The picture of a clip with its sound from another file. They are two
 * tracks of their own, so that everything that comes after, such as volume
 * and fades, finds one clip as always. */
- (mlt_producer)newMedia:(mlt_producer)picture
               withVoice:(NSString *)voice
                  ofClip:(VEClip *)clip
                   error:(NSError **)error
{
  int lengthFrames = mlt_producer_get_playtime(picture);
  mlt_producer sound = [self openFile: voice ofClip: clip asset: nil
                         lengthFrames: lengthFrames];
  if (sound == NULL)
    {
      if (error)
        *error = VEEngineError(VEMediaEngineErrorRenderFailed,
          _(@"The enhanced voice of a clip cannot be read."));
      return NULL;
    }
  [_clipProducers addObject: [NSValue valueWithPointer: sound]];
  mlt_playlist tracks[2];
  mlt_producer parts[2] = { picture, sound };
  for (int i = 0; i < 2; i++)
    {
      tracks[i] = [self playlist: error];
      if (tracks[i] == NULL)
        return NULL;
      mlt_playlist_append(tracks[i], parts[i]);
      [self notePlaylist: tracks[i] plays: parts[i]];
      /* 2 leaves the sound of a track out, 1 its picture. */
      mlt_properties_set_int(MLT_PLAYLIST_PROPERTIES(tracks[i]), "hide",
                             i == 0 ? 2 : 1);
    }
  mlt_tractor tractor = mlt_tractor_new();
  /* Its length is written to an export as a time, which needs the rate. */
  mlt_service_set_profile(MLT_TRACTOR_SERVICE(tractor), _profile);
  mlt_tractor_set_track(tractor, mlt_playlist_producer(tracks[0]), 0);
  mlt_tractor_set_track(tractor, mlt_playlist_producer(tracks[1]), 1);
  mlt_producer producer = MLT_TRACTOR_PRODUCER(tractor);
  mlt_producer_set_in_and_out(producer, 0, lengthFrames - 1);
  /* Closed before the playlists' media, which it listens to. */
  [_clipProducers insertObject: [NSValue valueWithPointer: producer]
                       atIndex: 0];
  return producer;
}

- (VEFilmFormat)filmFormat
{
  VEFilmFormat format = { _fps, _width, _height, _pixelScale };
  return format;
}

/* The text of a title on its way over its background, which stands still.
 * They are two tracks of their own, so that what comes after sees one
 * picture of the size of the frame, however high the text is. */
- (mlt_producer)newTitle:(mlt_producer)text
             movingAlong:(NSString *)path
                 payload:(NSDictionary *)payload
            lengthFrames:(int)lengthFrames
                   error:(NSError **)error
{
  /* A plate is a part of the text's picture. */
  NSColor *colour = [payload[VETitlePlateKey] boolValue] ? nil
    : [VEColorFromHexString(payload[VETitleBackgroundColorHexKey])
        colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  NSNumber *alpha = payload[VETitleBackgroundAlphaKey];
  NSString *resource = colour == nil ? @"#00000000"
    : [NSString stringWithFormat: @"#%02x%02x%02x%02x",
                (int)lround((alpha ? [alpha doubleValue] : 1.0) * 255.0),
                (int)lround([colour redComponent] * 255.0),
                (int)lround([colour greenComponent] * 255.0),
                (int)lround([colour blueComponent] * 255.0)];
  mlt_producer background =
    mlt_factory_producer(_profile, "color", [resource UTF8String]);
  mlt_transition move = mlt_factory_transition(_profile, "qtblend", NULL);
  if (background == NULL || move == NULL)
    {
      mlt_producer_close(background);
      mlt_transition_close(move);
      if (error)
        *error = VEMissingServiceError(background ? @"qtblend" : @"color");
      return NULL;
    }
  mlt_properties_set_int(MLT_PRODUCER_PROPERTIES(background), "length",
                         lengthFrames);
  mlt_producer_set_in_and_out(background, 0, lengthFrames - 1);

  mlt_tractor tractor = mlt_tractor_new();
  /* Its length is written to an export as a time, which needs the rate. */
  mlt_service_set_profile(MLT_TRACTOR_SERVICE(tractor), _profile);
  mlt_tractor_set_track(tractor, background, 0);
  mlt_tractor_set_track(tractor, text, 1);
  mlt_properties_set(MLT_TRANSITION_PROPERTIES(move), "rect",
                     [path UTF8String]);
  mlt_transition_set_in_and_out(move, 0, lengthFrames - 1);
  mlt_field_plant_transition(mlt_tractor_field(tractor), move, 0, 1);
  mlt_transition_close(move);
  mlt_producer_close(background);
  mlt_producer producer = MLT_TRACTOR_PRODUCER(tractor);
  mlt_producer_set_in_and_out(producer, 0, lengthFrames - 1);
  /* Closed before the text, which it listens to. */
  [_clipProducers insertObject: [NSValue valueWithPointer: producer]
                       atIndex: 0];
  return producer;
}

/* A clip begins and ends on the frames nearest to its times. Its length is
 * what lies between: rounded by itself it would move everything after it
 * by a part of a frame, clip by clip, away from the titles, the music and
 * the subtitles. */
- (int)framesOfClip:(VEClip *)clip
{
  return MAX(1, VEFrameForSeconds(clip.timelineEnd, _fps)
                - VEFrameForSeconds(clip.timelineStart, _fps));
}

/* How many frames two clips of the storyline have in common. */
- (int)framesOfClip:(VEClip *)clip before:(VEClip *)next
{
  return MAX(0, VEFrameForSeconds(clip.timelineEnd, _fps)
                - VEFrameForSeconds(next.timelineStart, _fps));
}

/* A clip is a small playlist of its own with everything that is set on
 * the clip attached to it, so its settings count from the clip's first
 * frame and stay with it wherever its frames are used: a mix takes them
 * from the playlist, not from the track. */
- (mlt_producer)producerForClip:(VEClip *)clip
                        onTrack:(VETrack *)track
                     heldFrames:(int)heldFrames
                          error:(NSError **)error
{
  int lengthFrames = [self framesOfClip: clip];
  mlt_producer media = [self mediaOfClip: clip onTrack: track
                            lengthFrames: lengthFrames error: error];
  if (media == NULL)
    return NULL;

  VEClipFilters *filters =
    [[[VEClipFilters alloc] initWithClip: clip
                                 project: _project
                                  format: [self filmFormat]
                            lengthFrames: lengthFrames
                              heldFrames: heldFrames] autorelease];
  NSString *path = [filters pathOfTitle];
  if (path != nil)
    media = [self newTitle: media movingAlong: path
                   payload: clip.titlePayload lengthFrames: lengthFrames
                     error: error];
  if (media == NULL)
    return NULL;

  /* The outgoing picture stands still while a move runs, the way an
   * effects machine froze it in its frame store before flying the new
   * picture in. */
  if (heldFrames > 0)
    {
      VEFilterSpec *freeze =
        [VEFilterSpec filterWithService: @"freeze" settings: @{
          @"frame": [NSString stringWithFormat: @"%d",
                              lengthFrames - heldFrames] }];
      mlt_filter hold = [self attach: freeze to: MLT_PRODUCER_SERVICE(media)
                               error: error];
      if (hold == NULL)
        return NULL;
      int end = mlt_producer_get_in(media) + lengthFrames;
      mlt_filter_set_in_and_out(hold, end - heldFrames, end - 1);
    }

  mlt_playlist playlist = [self playlist: error];
  if (playlist == NULL)
    return NULL;
  mlt_playlist_append(playlist, media);
  [self notePlaylist: playlist plays: media];
  /* Media that ends before the clip does, by a frame lost to rounding or
   * because the file was replaced by a shorter one, stays on its last
   * picture; the clips behind it would move otherwise. */
  int missing = lengthFrames - mlt_producer_get_playtime(media);
  if (missing > 0)
    {
      int last = mlt_producer_get_out(media);
      mlt_playlist_append_io(playlist, mlt_producer_cut_parent(media),
                             last, last);
      [self notePlaylist: playlist plays: media];
      mlt_playlist_repeat_clip(playlist, 1, missing);
    }

  mlt_producer producer = mlt_playlist_producer(playlist);
  mlt_service service = MLT_PRODUCER_SERVICE(producer);
  if (track.mediaType == VETrackMediaTypeVideo)
    {
      for (VETransitionModel *transition in
             [NSArray arrayWithObjects: clip.transitionIn ?: clip.transitionOut,
                                        clip.transitionOut, nil])
        if ([transition.transitionID isEqualToString:
               VETransitionRandomDissolve])
          filters.grainMap = [self lumaMapForID: VETransitionRandomDissolve];
      for (NSString *name in [VEClipFilters unreadableEffectFilesOfClip: clip])
        [self noteClip: clip withoutFile: name];
      filters.clickRings = [self clickRingsOfClip: clip];
      NSArray<VEFilterSpec *> *picture = [filters pictureFilters: error];
      if (picture == nil
          || ![self attachAll: picture to: service error: error])
        return NULL;
    }
  if (!clip.isTitleClip
      && ![self attachAll: [filters soundFilters] to: service error: error])
    return NULL;
  return producer;
}

/* What the whole track does to its sound: one gain and one place
 * between the speakers for everything on it, on top of what each clip
 * says for itself. */
- (NSArray<VEFilterSpec *> *)soundFiltersOfTrack:(VETrack *)track
{
  NSMutableArray<VEFilterSpec *> *filters = [NSMutableArray array];
  if (fabs(track.gain - 1.0) > 1e-9)
    [filters addObject:
      [VEFilterSpec filterWithService: @"volume"
                             settings: @{ @"gain": VENum(track.gain) }]];
  /* The panner counts from the left speaker at 0 to the right at 1, while
   * a track says -1 left, 0 middle, 1 right. It does nothing with its
   * split unless it is given a start as well. */
  if (fabs(track.pan) > 1e-9)
    [filters addObject:
      [VEFilterSpec filterWithService: @"panner" settings: @{
        @"channel": @"-1",
        @"start": @"0.5",
        @"split": VENum((track.pan + 1.0) / 2.0) }]];
  return filters;
}

#pragma mark - Playlists and compositing

#pragma mark - Storyline transitions (SPEC 16)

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
- (NSString *)lumaMapForID:(NSString *)tid
{
  BOOL rightwards = [tid isEqualToString: VETransitionWipeRight];
  BOOL leftwards = [tid isEqualToString: VETransitionWipeLeft];
  BOOL random = [tid isEqualToString: VETransitionRandomDissolve];
  if (!rightwards && !leftwards && !random)
    return nil;
  if (_lumaMaps[tid] != nil)
    return _lumaMaps[tid];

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

  NSString *path =
    [self pathForNewFile: [tid stringByAppendingPathExtension: @"pgm"]];
  if (![pgm writeToFile: path atomically: YES])
    [NSException raise: NSGenericException
                format: @"The wipe map %@ cannot be written", path];
  _lumaMaps[tid] = path;
  return path;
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
- (BOOL)attachBorderWidth:(double)borderWidth
                    hex:(NSString *)borderHex
                  toMix:(int)mixIndex
                  start:(VEMoveStart)start
                 frames:(int)frames
             inPlaylist:(mlt_playlist)playlist
                  error:(NSError **)error
{
  if (borderWidth <= 0.0)
    return YES;
  mlt_producer mix = mlt_playlist_get_clip(playlist, mixIndex);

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

  /* drawbox wants 0xRRGGBB or a name, the model keeps #RRGGBB. */
  NSString *colour = [borderHex hasPrefix: @"#"]
    ? [@"0x" stringByAppendingString: [borderHex substringFromIndex: 1]]
    : (borderHex ?: @"white");
  VEFilterSpec *border =
    [VEFilterSpec filterWithService: @"avfilter.drawbox" settings: @{
      @"av.x": [xs componentsJoinedByString: @";"],
      @"av.y": [ys componentsJoinedByString: @";"],
      @"av.w": [ws componentsJoinedByString: @";"],
      @"av.h": [hs componentsJoinedByString: @";"],
      @"av.color": colour,
      @"av.thickness": [NSString stringWithFormat: @"%d",
                                 MAX(2, (int)lround(borderPixels))] }];
  return [self attach: border to: MLT_PRODUCER_SERVICE(mix)
                error: error] != NULL;
}

/* Overlaps playlist entry index with the next one by blending the
 * pictures with luma (and its map for wipes) and the sound with mix, so
 * both crossfade. A move puts the arriving picture over the outgoing one
 * instead, which its clip holds still while it travels. */
- (BOOL)mixEntry:(int)index
      withNextFor:(int)frames
       transition:(VETransitionModel *)model
      colourFirst:(BOOL)colourFirst
       inPlaylist:(mlt_playlist)playlist
            error:(NSError **)error
{
  VEMoveStart move;
  BOOL isMove = model != nil
                && VEMoveStartForTransition(model.transitionID, &move);
  NSString *service = isMove ? @"qtblend" : @"luma";
  mlt_transition picture =
    mlt_factory_transition(_profile, service.UTF8String, NULL);
  if (!picture)
    {
      if (error)
        *error = VEMissingServiceError(service);
      return NO;
    }
  if (isMove)
    [self setUpMove: move onTransition: picture forFrames: frames];
  NSString *map = !isMove && model != nil
    ? [self lumaMapForID: model.transitionID] : nil;
  if (map != nil)
    {
      mlt_properties lp = mlt_transition_properties(picture);
      mlt_properties_set(lp, "resource", [map UTF8String]);
      /* a slightly soft edge keeps a wipe from stair-stepping */
      if (![model.transitionID isEqualToString: VETransitionRandomDissolve])
        mlt_properties_set(lp, "softness", "0.05");
    }
  BOOL mixed = mlt_playlist_mix(playlist, index, frames, picture) == 0;
  mlt_transition_close(picture);   // the mix keeps its own reference
  if (!mixed)
    {
      if (error)
        *error = VEMissingServiceError(@"playlist mix");
      return NO;
    }
  if (isMove)
    {
      int mixIndex = mlt_playlist_clip_is_mix(playlist, index) ? index : index + 1;
      if (![self attachBorderWidth: model.borderWidth
                               hex: model.borderColorHex
                             toMix: mixIndex
                             start: move
                            frames: frames
                        inPlaylist: playlist
                             error: error])
        return NO;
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

  mlt_transition sound = mlt_factory_transition(_profile, "mix", NULL);
  if (!sound)
    {
      if (error)
        *error = VEMissingServiceError(@"mix");
      return NO;
    }
  mlt_properties mp = mlt_transition_properties(sound);
  mlt_properties_set(mp, "start", "0");
  mlt_properties_set(mp, "end", "1");
  /* the mix follows the shortened first entry, or replaces it when the
   * mix used all of it (a colour clip at the start of the storyline) */
  int mixIndex = mlt_playlist_clip_is_mix(playlist, index) ? index : index + 1;
  mixed = mlt_playlist_clip_is_mix(playlist, mixIndex)
          && mlt_playlist_mix_add(playlist, mixIndex, sound) == 0;
  mlt_transition_close(sound);
  if (!mixed)
    {
      if (error)
        *error = VEMissingServiceError(@"playlist mix");
      return NO;
    }
  return YES;
}

- (BOOL)insertColour:(VETransitionModel *)model
              frames:(int)frames
             atEntry:(int)index
          inPlaylist:(mlt_playlist)playlist
               error:(NSError **)error
{
  mlt_producer colour =
    mlt_factory_producer(_profile, "color", (char *) VETransitionColour(model));
  if (!colour)
    {
      if (error)
        *error = VEMissingServiceError(@"color");
      return NO;
    }
  mlt_properties_set_int(mlt_producer_properties(colour), "length", frames);
  mlt_producer_set_in_and_out(colour, 0, frames - 1);
  mlt_playlist_insert(playlist, colour, index, 0, frames - 1);
  [self notePlaylist: playlist plays: colour];
  [_clipProducers addObject: [NSValue valueWithPointer: colour]];
  return YES;
}

/* A transition that is a cut is none. */
static VETransitionModel *VEVisibleTransition(VETransitionModel *transition)
{
  return [transition.transitionID isEqualToString: VETransitionCut]
    ? nil : transition;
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
                                   error:(NSError **)error
{
  int count = (int) [clips count];
  for (int i = count - 1; i >= 0; i--)
    {
      VEClip *clip = clips[i];
      int length = [self framesOfClip: clip];
      VETransitionModel *out = VEVisibleTransition(clip.transitionOut);
      if (out != nil && i + 1 < count && [out overlapsClips])
        {
          int frames = [self framesOfClip: clip before: clips[i + 1]];
          if (frames > 0
              && ![self mixEntry: i withNextFor: frames transition: out
                     colourFirst: NO inPlaylist: playlist error: error])
            return NO;
        }
      else if (out != nil && i + 1 < count)
        {
          int nextLength = [self framesOfClip: clips[i + 1]];
          int half = MIN(VEFrameForSeconds(out.durationSeconds / 2.0, _fps),
                         MIN(length, nextLength) / 2);
          if (half > 0
              && (![self insertColour: out frames: 2 * half atEntry: i + 1
                           inPlaylist: playlist error: error]
                  || ![self mixEntry: i + 1 withNextFor: half transition: nil
                         colourFirst: YES inPlaylist: playlist error: error]
                  || ![self mixEntry: i withNextFor: half transition: nil
                         colourFirst: NO inPlaylist: playlist error: error]))
            return NO;
        }
      else if (out != nil)
        {
          int frames = MIN(VEFrameForSeconds(out.durationSeconds, _fps),
                           length / 2);
          if (frames > 0
              && (![self insertColour: out frames: frames atEntry: i + 1
                           inPlaylist: playlist error: error]
                  || ![self mixEntry: i withNextFor: frames transition: nil
                         colourFirst: NO inPlaylist: playlist error: error]))
            return NO;
        }

      VETransitionModel *in = VEVisibleTransition(clip.transitionIn);
      if (i == 0 && in != nil)
        {
          int frames = MIN(VEFrameForSeconds(in.durationSeconds, _fps),
                           length / 2);
          if (frames > 0
              && (![self insertColour: in frames: frames atEntry: 0
                           inPlaylist: playlist error: error]
                  || ![self mixEntry: 0 withNextFor: frames transition: nil
                         colourFirst: YES inPlaylist: playlist error: error]))
            return NO;
        }
    }
  return YES;
}

/* How many frames of a clip's end lie under a picture that moves in. */
- (int)heldFramesOfClip:(VEClip *)clip before:(VEClip *)next
{
  if (next == nil || ![VETransitionModel
                        isMoveTransitionID: clip.transitionOut.transitionID])
    return 0;
  return [self framesOfClip: clip before: next];
}

- (BOOL)append:(VEClip *)clip
        before:(VEClip *)next
       onTrack:(VETrack *)track
            to:(mlt_playlist)playlist
         error:(NSError **)error
{
  mlt_producer producer =
    [self producerForClip: clip
                  onTrack: track
               heldFrames: [self heldFramesOfClip: clip before: next]
                    error: error];
  if (producer == NULL)
    return NO;
  mlt_playlist_append(playlist, producer);
  [self notePlaylist: playlist plays: producer];
  return YES;
}

/* A part of the storyline. It is gapless and its clips are laid out by the
 * model with their transition overlaps, so the clips go in at full length
 * and the boundaries then become mixes. */
- (mlt_playlist)playlistForPart:(NSArray<VEClip *> *)clips
                    ofStoryline:(VETrack *)track
                          error:(NSError **)error
{
  mlt_playlist playlist = [self playlist: error];
  if (playlist == NULL)
    return NULL;
  NSUInteger count = [clips count];
  for (NSUInteger i = 0; i < count; i++)
    if (![self append: clips[i] before: i + 1 < count ? clips[i + 1] : nil
              onTrack: track to: playlist error: error])
      return NULL;
  if (![self applyStorylineTransitionsOfClips: clips
                                   toPlaylist: playlist
                                        error: error])
    return NULL;
  return playlist;
}

/* MLT counts through a whole playlist after each change of it, which made
 * every edit of a film with hundreds of clips slow. A long storyline is
 * therefore a playlist of shorter ones, divided at plain cuts. */
- (mlt_playlist)playlistForStoryline:(VETrack *)track error:(NSError **)error
{
  static const NSUInteger kPart = 16;
  NSArray<VEClip *> *clips = track.clips;
  NSUInteger count = [clips count];
  if (count <= 2 * kPart)
    return [self playlistForPart: clips ofStoryline: track error: error];

  mlt_playlist whole = [self playlist: error];
  if (whole == NULL)
    return NULL;
  NSUInteger first = 0;
  for (NSUInteger i = 1; i <= count; i++)
    {
      if (i < count && (i - first < kPart
                        || VEVisibleTransition(clips[i - 1].transitionOut)))
        continue;
      mlt_playlist part =
        [self playlistForPart: [clips subarrayWithRange:
                                        NSMakeRange(first, i - first)]
                  ofStoryline: track error: error];
      if (part == NULL)
        return NULL;
      mlt_playlist_append(whole, mlt_playlist_producer(part));
      [self notePlaylist: whole plays: mlt_playlist_producer(part)];
      first = i;
    }
  return whole;
}

/* On any other track a clip is where its start says. Blanks fill the
 * gaps, so playlist time is timeline time. */
- (mlt_playlist)playlistForClips:(NSArray<VEClip *> *)clips
                         onTrack:(VETrack *)track
                           error:(NSError **)error
{
  mlt_playlist playlist = [self playlist: error];
  if (playlist == NULL)
    return NULL;
  for (VEClip *clip in clips)
    {
      int start = VEFrameForSeconds(clip.timelineStart, _fps);
      int gap = start - mlt_producer_get_playtime(
                          mlt_playlist_producer(playlist));
      if (gap > 0)
        mlt_playlist_blank(playlist, gap - 1);
      if (![self append: clip before: nil onTrack: track to: playlist
                  error: error])
        return NULL;
    }
  return playlist;
}

/* A playlist plays one clip at a time, so clips of a track that overlap
 * go into as many layers as it takes, the later ones above. */
- (NSArray<NSArray<VEClip *> *> *)layersOfTrack:(VETrack *)track
{
  NSArray<VEClip *> *order =
    [track.clips sortedArrayUsingComparator: ^NSComparisonResult(VEClip *a,
                                                                 VEClip *b) {
      return [@(a.timelineStart) compare: @(b.timelineStart)];
    }];
  NSMutableArray<NSMutableArray<VEClip *> *> *layers = [NSMutableArray array];
  for (VEClip *clip in order)
    {
      NSMutableArray<VEClip *> *room = nil;
      for (NSMutableArray<VEClip *> *layer in layers)
        if (VEFrameForSeconds([[layer lastObject] timelineEnd], _fps)
            <= VEFrameForSeconds(clip.timelineStart, _fps))
          {
            room = layer;
            break;
          }
      if (room == nil)
        {
          room = [NSMutableArray array];
          [layers addObject: room];
        }
      [room addObject: clip];
    }
  return layers;
}

/* QPainter's composition modes, by which the compositor names them. */
static int VECompositingOfBlendMode(VEBlendMode mode)
{
  switch (mode)
    {
      case VEBlendModeNormal: return 0;
      case VEBlendModeMultiply: return 13;
      case VEBlendModeScreen: return 14;
      case VEBlendModeOverlay: return 15;
      case VEBlendModeHardLight: return 20;
      case VEBlendModeSoftLight: return 21;
      case VEBlendModeDifference: return 22;
      case VEBlendModeExclusion: return 23;
    }
  return 0;
}

- (BOOL)plantCompositorAtSlot:(int)slot
                    blendMode:(VEBlendMode)mode
                         from:(int)first
                           to:(int)last
                        error:(NSError **)error
{
  mlt_transition composite =
    mlt_factory_transition(_profile, "qtblend", NULL);
  if (!composite)
    {
      if (error)
        *error = VEMissingServiceError(@"qtblend");
      return NO;
    }
  mlt_properties_set_int(MLT_TRANSITION_PROPERTIES(composite), "compositing",
                         VECompositingOfBlendMode(mode));
  mlt_transition_set_in_and_out(composite, first, last);
  mlt_field_plant_transition(mlt_tractor_field(_tractor), composite, 0, slot);
  mlt_transition_close(composite);
  return YES;
}

/* Lays the clips over everything below them. They do the rest themselves:
 * where they are, how large and how transparent is in their own filters.
 * One compositor serves them all unless they blend in different ways. The
 * storyline has nothing below it that it could blend with. */
- (BOOL)compositeClips:(NSArray<VEClip *> *)clips
               onTrack:(VETrack *)track
                atSlot:(int)slot
                 error:(NSError **)error
{
  BOOL blends = NO;
  if (track.kind != VETrackKindMain)
    for (VEClip *clip in clips)
      blends = blends || clip.blendMode != VEBlendModeNormal;
  if (!blends)
    return [self plantCompositorAtSlot: slot blendMode: VEBlendModeNormal
                                  from: 0 to: 0 error: error];
  for (VEClip *clip in clips)
    {
      int first = VEFrameForSeconds(clip.timelineStart, _fps);
      int length = [self framesOfClip: clip];
      if (![self plantCompositorAtSlot: slot blendMode: clip.blendMode
                                  from: first to: first + length - 1
                                 error: error])
        return NO;
    }
  return YES;
}

/* The sound of a layer is added to that of the layers below it at its own
 * level. A field without this passes on the topmost sound only. */
- (BOOL)plantSoundMixAtSlot:(int)slot error:(NSError **)error
{
  mlt_transition mix = mlt_factory_transition(_profile, "mix", NULL);
  if (!mix)
    {
      if (error)
        *error = VEMissingServiceError(@"mix");
      return NO;
    }
  mlt_properties p = MLT_TRANSITION_PROPERTIES(mix);
  mlt_properties_set_int(p, "always_active", 1);
  mlt_properties_set_int(p, "sum", 1);
  mlt_field_plant_transition(mlt_tractor_field(_tractor), mix, 0, slot);
  mlt_transition_close(mix);
  return YES;
}

/* Sounds that are added up can be louder than a file or a loudspeaker can
 * hold. The whole mix is then turned down for that moment; whatever fits
 * passes through unchanged. */
- (BOOL)limitSound:(NSError **)error
{
  VEFilterSpec *limiter =
    [VEFilterSpec filterWithService: @"avfilter.alimiter" settings: @{
      @"av.limit": @"1", @"av.level": @"0",
      @"av.attack": @"5", @"av.release": @"100" }];
  return [self attach: limiter to: MLT_TRACTOR_SERVICE(_tractor)
                error: error] != NULL;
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
    [self synchronizeWithProject: _project error: NULL];
  return _tractor != NULL;
}

- (NSArray<NSString *> *)clipIDsWithoutMedia
{
  if (![self graphIsReady])
    return @[];
  return [NSArray arrayWithArray: _clipsWithoutMedia];
}

- (BOOL)synchronizeWithProject:(VEProject *)project
                    error:(NSError **)error
{
  _graphIsStale = NO;
  NSError *problem = nil;
  BOOL built = [self buildGraphForProject: project error: &problem];
  /* Half a graph would show half a film. */
  if (!built)
    [self destroyGraph];
  self.graphError = built ? nil : problem;
  if (error)
    *error = problem;
  return built;
}

- (BOOL)buildGraphForProject:(VEProject *)project error:(NSError **)error
{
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

  [project retain];
  [_project release];
  _project = project;

  [self destroyGraph];
  if (_media == nil)
    _media = [[VEMediaPool alloc] initWithProfile: _profile purpose: _purpose];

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
   * before. Audio tracks get no compositor.
   *
   * Muting a track and playing another one alone are about sound: the
   * pictures stay in the film. Titles make no sound, and the timeline has
   * no buttons for them, so what an older project says there is not heard
   * of. */
  NSArray<VETrack *> *orderedTracks =
    [self compositeOrderForTimeline: project.timeline];

  BOOL anyTrackSoloed = NO;
  for (VETrack *track in orderedTracks)
    {
      if (track.soloed && track.kind != VETrackKindTitles)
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
      BOOL silent = track.kind != VETrackKindTitles
        && (track.muted || (anyTrackSoloed && !track.soloed));
      if (track.clips.count == 0
          || (_purpose == VEMediaForSound && track.kind == VETrackKindTitles)
          || (silent && track.mediaType != VETrackMediaTypeVideo))
        continue;

      BOOL storyline = track.kind == VETrackKindMain;
      NSArray<NSArray<VEClip *> *> *layers =
        storyline ? @[ track.clips ] : [self layersOfTrack: track];
      for (NSArray<VEClip *> *clips in layers)
        {
          mlt_playlist playlist = storyline
            ? [self playlistForStoryline: track error: error]
            : [self playlistForClips: clips onTrack: track error: error];
          if (playlist == NULL
              || ![self attachAll: [self soundFiltersOfTrack: track]
                               to: MLT_PLAYLIST_SERVICE(playlist)
                            error: error])
            return NO;
          mlt_multitrack_connect(multitrack, mlt_playlist_producer(playlist),
                                 slot);
          /* A file whose sound alone is used may have pictures too. */
          if (track.mediaType != VETrackMediaTypeVideo)
            mlt_properties_set_int(MLT_PLAYLIST_PROPERTIES(playlist),
                                   "hide", 1);
          if (silent)
            mlt_properties_set_int(MLT_PLAYLIST_PROPERTIES(playlist),
                                   "hide", 2);
          else if (![self plantSoundMixAtSlot: slot error: error])
            return NO;
          if (track.mediaType == VETrackMediaTypeVideo
              && _purpose != VEMediaForSound
              && ![self compositeClips: clips onTrack: track atSlot: slot
                                 error: error])
            return NO;
          slot++;
        }
    }

  if (![self limitSound: error] || ![self attachSubtitles: error])
    return NO;
  [_media closeUnused];
  [self removeUnusedTitles];
  _durationSeconds = (double) totalFrames / _fps;
  return YES;
}

/* Subtitles are burned into the finished picture, so the filter sits on
 * the tractor rather than on a clip. FFmpeg's subtitle filter reads a
 * file, so the project's lines are written next to the graph. */
- (BOOL)attachSubtitles:(NSError **)error
{
  if (_subtitleFilePath != nil)
    [[NSFileManager defaultManager] removeItemAtPath: _subtitleFilePath
                                               error: NULL];
  [_subtitleFilePath release];
  _subtitleFilePath = nil;
  if ([_project.subtitles count] == 0)
    return YES;

  /* A new name for every graph: the filter reads its file only once. */
  _subtitleFilePath = [[self pathForNewFile:
    [NSString stringWithFormat: @"subtitles-%@.srt",
              [[NSUUID UUID] UUIDString]]] copy];
  if (![VESubtitleFile writeSubtitles: _project.subtitles
                                toURL: [NSURL fileURLWithPath: _subtitleFilePath]
                                error: error])
    return NO;
  VEFilterSpec *filter =
    [VEFilterSpec filterWithService: @"avfilter.subtitles"
                           settings: @{ @"av.filename": _subtitleFilePath }];
  return [self attach: filter to: MLT_TRACTOR_SERVICE(_tractor)
                error: error] != NULL;
}

#pragma mark - Pulling frames

/* The film's frame at a time, clamped to the film. */
- (int)frameNumberAtTime:(double)seconds
{
  double duration = [self duration];
  if (duration > 0.0 && seconds >= duration)
    seconds = duration - 0.5 / _fps;
  return VEFrameForSeconds(MAX(0.0, seconds), _fps);
}

- (mlt_frame)newFrame:(int)number
{
  setlocale(LC_NUMERIC, "C");
  [_media takeMediaOfFrame: number];
  mlt_producer_seek(MLT_TRACTOR_PRODUCER(_tractor), number);
  mlt_frame frame = NULL;
  if (mlt_service_get_frame(MLT_TRACTOR_SERVICE(_tractor), &frame, 0) != 0)
    return NULL;
  return frame;
}

/* What the sound of a moment looks like, as sixteen bands from low to
 * high, each between nothing and full. The viewer draws these; they come
 * from the frame's own audio, so what is drawn is what is heard. */
- (NSArray<NSNumber *> *)audioFrequencyBandsAtTime:(double)seconds
{
  if (![self graphIsReady])
    return nil;
  mlt_frame frame = [self newFrame: [self frameNumberAtTime: seconds]];
  if (frame == NULL)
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

/* A picture of the film, as large as fits into the given size. */
- (NSImage *)imageOfFrame:(int)number fitting:(NSSize)size
{
  mlt_frame mltFrame = [self newFrame: number];
  if (mltFrame == NULL)
    return nil;
  double fit = MIN(size.width / _width, size.height / _height);
  /* Even numbers, as video with a colour for every four pixels has. */
  int outW = MAX(16, (int)(_width * fit)) & ~1;
  int outH = MAX(16, (int)(_height * fit)) & ~1;
  mlt_properties_set_double(_shown, "scale", (double)outH / _height);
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

/* The picture on the viewer is good enough when there is one. */
- (NSImage *)renderPiPFrameAtTime:(double)seconds
{
  if (![self graphIsReady])
    return nil;
  int frame = [self frameNumberAtTime: seconds];
  NSImage *shown = _frameCache[@(frame)];
  return shown != nil ? [[shown retain] autorelease]
    : [self imageOfFrame: frame fitting: NSMakeSize(320, 180)];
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

- (double)frameRate
{
  return _fps;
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

/* A disk can be taken away, and come back, while the film is open. */
- (void)lookAfterFiles
{
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  if (fabs(now - _filesLookedAt) < 2.0)
    return;
  _filesLookedAt = now;
  for (NSString *path in _filesThere)
    if ((access([path fileSystemRepresentation], R_OK) == 0)
          != [_filesThere[path] boolValue])
      {
        [self projectDidChange];
        return;
      }
}

- (NSImage *)renderFrameAtTime:(double)seconds
{
  [self lookAfterFiles];
  if (![self graphIsReady])
    return nil;
  int frame = [self frameNumberAtTime: seconds];
  /* A step or two forward is a film that plays. */
  BOOL plays = frame > _lastFrame && frame - _lastFrame < _fps / 2.0;
  _lastFrame = frame;

  NSNumber *key = @(frame);
  NSImage *cached = _frameCache[key];
  if (cached != nil)
    {
      [_frameCacheOrder removeObject: key];
      [_frameCacheOrder addObject: key];
      return [[cached retain] autorelease];
    }

  NSImage *image = [self imageOfFrame: frame fitting: _previewSize];
  if (image != nil)
    [self cacheFrame: image atFrame: frame];
  if (plays && image != nil)
    [_media prepareAfterFrame: frame width: (int) [image size].width
                       height: (int) [image size].height];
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
  /* Names of properties that are ours start with this. */
  mlt_properties_set(MLT_CONSUMER_PROPERTIES(consumer), "store", "videoedit");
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

  /* The original instead would be a film that nobody asked for. */
  for (VEVoiceRequest *request in [VEVoiceRequest requestsOfProject: copy])
    if ([[VEVoiceCache sharedCache] pathOfRequest: request] == nil)
      {
        if (error)
          *error = VEEngineError(VEMediaEngineErrorVoiceNotReady,
            [NSString stringWithFormat:
              _(@"The enhanced voice of %@ is not ready."),
              [request.sourcePath lastPathComponent]]);
        [copy release];
        return nil;
      }

  VEMLTEngine *engine = [VEMLTEngine new];
  engine->_purpose = VEMediaForExport;
  engine.useProxies = NO;
  engine->_pixelScale = MIN((double)width / project.settings.width,
                            (double)height / project.settings.height);
  NSString *xml = nil;
  BOOL built = [engine synchronizeWithProject: copy error: error];
  if (built && [engine->_missingFiles count] > 0)
    {
      built = NO;
      if (error)
        *error = VEEngineError(VEMediaEngineErrorMissingMedia,
          [NSString stringWithFormat: @"%@\n%@",
            _(@"The film cannot be exported because these files are missing "
              @"or cannot be read:"),
            [engine->_missingFiles componentsJoinedByString: @"\n"]]);
    }
  if (built)
    {
      if (engine->_filesDirectory != nil)
        mlt_properties_set(MLT_TRACTOR_PROPERTIES(engine->_tractor),
                           [VEGraphFilesProperty UTF8String],
                           [engine->_filesDirectory UTF8String]);
      xml = [engine mltXMLString];
      /* The files now belong to the export, which runs after this. */
      if (xml != nil)
        {
          [engine->_filesDirectory release];
          engine->_filesDirectory = nil;
        }
    }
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

#pragma mark - What the inspector says it changed

/* The project already has the new value when one of these is sent, and
 * building the graph again takes no time that a slider would notice. */
- (void)updateVolume:(double)volume onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateOpacity:(double)opacity onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateSpeed:(double)speed onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateFadeIn:(double)fadeIn onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateFadeOut:(double)fadeOut onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateOpacityFadeIn:(double)fadeIn onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateOpacityFadeOut:(double)fadeOut onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateAutoMotionPreset:(VEAutoMotionPreset)preset onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateFlipHorizontal:(BOOL)flip onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateFlipVertical:(BOOL)flip onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateBlendMode:(VEBlendMode)blendMode onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateAudioGain:(double)gain onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateEffectAtIndex:(NSUInteger)index onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateAudioEffectAtIndex:(NSUInteger)index onClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

- (void)updateDuckingOnClipWithID:(NSString *)clipID
{
  [self projectDidChange];
}

#pragma mark - Playing sound

/* Left alone, SDL prefers a sound server to the system's own sound, and
 * would start one. */
static void VEUseSystemSound(void)
{
  /* ALSA's way to JACK would start a server that the user has ended. */
  setenv("JACK_NO_START_SERVER", "1", 0);
#if defined(__linux__)
  setenv("SDL_AUDIODRIVER", "alsa", 0);
#elif defined(__OpenBSD__)
  setenv("SDL_AUDIODRIVER", "sndio", 0);
#elif defined(__NetBSD__)
  setenv("SDL_AUDIODRIVER", "netbsd", 0);
#else
  setenv("SDL_AUDIODRIVER", "dsp", 0);
#endif
}

/* SDL plays through the system's own sound. While JACK runs, the Sound
 * preferences lead ALSA's default device to it, so nothing else is needed
 * here. MLT's own JACK consumer is not offered: it starts its callback before
 * its buffers are there (7.30) and crashes at some presses of Play. Nor is
 * RtAudio, which picks a sound system by itself and cannot be told which.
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
  VEUseSystemSound();
  return @[ @"sdl2_audio", @"sdl_audio" ];
}

/* Reads one frame of sound, which opens the files. Done by the sound output
 * itself it came late and took the processor away from the first pictures. */
- (void)openSoundOfFrame:(int)number
{
  mlt_frame frame = [self newFrame: number];
  if (frame == NULL)
    return;
  mlt_audio_format format = mlt_audio_s16;
  int frequency = 48000, channels = 2;
  int samples = mlt_audio_calculate_frame_samples(_fps, frequency, number);
  void *audio = NULL;
  mlt_frame_get_audio(frame, &audio, &format, &frequency, &channels, &samples);
  mlt_frame_close(frame);
}

/* Brings the decoder to the first picture after a moment that is not in the
 * cache yet. The one on the screen is, and often those after it too, while
 * the decoder is somewhere else in the film. */
- (void)decodeFirstPictureAfterTime:(double)seconds
{
  int frame = [self frameNumberAtTime: seconds] + 1;
  int last = frame + (int) lrint(10.0 * _fps);
  while (frame < last && _frameCache[@(frame)] != nil)
    frame++;
  if (frame < last)
    [self renderFrameAtTime: frame / _fps];
}

- (BOOL)startAudioPlaybackAtTime:(double)seconds
{
  self.soundError = nil;
  if (_project == nil)
    return NO;
  [self decodeFirstPictureAfterTime: seconds];

  if (_audioEngine == nil)
    {
      _audioEngine = [[VEMLTEngine alloc] init];
      _audioEngine->_purpose = VEMediaForSound;
    }
  NSError *error = nil;
  if (![_audioEngine synchronizeWithProject: _project error: &error])
    {
      self.soundError = error;
      return NO;
    }
  if (_audioEngine->_tractor == NULL)
    return NO;

  /* A fresh press of Play restarts cleanly rather than layering a second
   * stream over a first one still winding down. */
  [self stopAudioPlayback];

  mlt_consumer consumer = NULL;
  NSArray<NSString *> *candidates = [self audioConsumerCandidateNames];
  if ([candidates count] == 0)
    return NO;
  for (NSString *name in candidates)
    {
      consumer = mlt_factory_consumer(_audioEngine->_profile,
                                      name.UTF8String, NULL);
      if (consumer != NULL)
        break;
    }
  if (consumer == NULL)
    {
      self.soundError = VEEngineError(VEMediaEngineErrorServiceUnavailable,
        _(@"The media engine on this system cannot play sound."));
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
  mlt_properties_set_double(cp, "volume", _playbackVolume);

  int frame = VEFrameForSeconds(seconds, _audioEngine->_fps);
  [_audioEngine openSoundOfFrame: frame];
  mlt_producer_seek(MLT_TRACTOR_PRODUCER(_audioEngine->_tractor), frame);

  if (mlt_consumer_connect(consumer,
                           MLT_TRACTOR_SERVICE(_audioEngine->_tractor)) != 0
      || mlt_consumer_start(consumer) != 0)
    {
      self.soundError = VEEngineError(VEMediaEngineErrorServiceUnavailable,
        _(@"The sound output could not be opened."));
      mlt_consumer_close(consumer);
      return NO;
    }

  _audioConsumer = consumer;
  return YES;
}

- (void)setPlaybackVolume:(double)volume
{
  _playbackVolume = volume;
  if (_audioConsumer != NULL)
    mlt_properties_set_double(mlt_consumer_properties(_audioConsumer),
                              "volume", volume);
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
