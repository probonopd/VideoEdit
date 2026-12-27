/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReaderPrivate.h"

#import "TimelineController.h"
#import "VEAudioEffect.h"
#import "VEHexColor.h"
#import "VESubtitle.h"
#import "VETimecode.h"
#import "VETimelineMarker.h"
#import "VETimelineView.h"
#import "ViewerController.h"

#include <math.h>

/* How many of each an answer that is not about them names. */
static const NSUInteger kFewIDs = 50;
static const NSUInteger kFewMarkers = 20;
static const NSUInteger kFewProblems = 40;
static const NSUInteger kClips = 100;
static const NSUInteger kMostClips = 500;
static const NSUInteger kLines = 200;
static const NSUInteger kMostLines = 1000;

/* The first of a list, for an answer that says how many there are. */
static NSArray *First (NSArray *list, NSUInteger count)
{
  return [list count] <= count ? list
    : [list subarrayWithRange: NSMakeRange (0, count)];
}

static NSString *Count (NSUInteger count, NSString *one, NSString *many)
{
  return count == 1 ? [@"1 " stringByAppendingString: one]
    : [NSString stringWithFormat: @"%lu %@", (unsigned long)count, many];
}

@implementation VEAgentReader (Film)

+ (NSArray<NSDictionary *> *)filmMethods
{
  NSDictionary *from = VEAgentTimeSchema (@"Where in the film to begin.");
  NSDictionary *to = VEAgentTimeSchema (@"Where in the film to end.");
  return @[
    @{ @"name": @"describe", @"tool": @"describe_film",
       @"description":
         @"The film in short: length, frame, tracks, media, markers, what is "
         @"missing, playhead and selection, what is measurably unfinished "
         @"(gaps, black, texts over each other, silence, clipped sound) and "
         @"what of that was not measured yet. It is about the film in front "
         @"unless \"document\" says another; \"otherFilms\" has the ids of "
         @"those. Begin with this.",
       @"inputSchema": VEAgentParameters (@{}, nil) },
    @{ @"name": @"getTimeline", @"tool": @"get_timeline",
       @"description":
         @"The clips of the film by track, with their ids, their times in the "
         @"film (start, end) and in their media (in, out), and what is set on "
         @"them. Without \"from\" and \"to\" all of it; \"leftOut\" says "
         @"where to go on. With \"clip\" everything about that one: effects "
         @"with values and ranges, keyframes, transitions, sound. With "
         @"\"what\" the files of the media library, the markers or the "
         @"subtitles instead.",
       @"inputSchema": VEAgentParameters (@{
         @"clip": VEAgentTextSchema (@"The id of a clip, and nothing else."),
         @"what": VEAgentWordSchema (
           @[ @"clips", @"media", @"markers", @"subtitles" ],
           @"What to list; clips without it."),
         @"from": from, @"to": to,
         @"limit": VEAgentNumberSchema (@"integer", 1, kMostClips,
           @"The most clips to list; 100 without it.") }, nil) },
    @{ @"name": @"listMedia",
       @"description": @"The media library, and how often each file is used.",
       @"inputSchema": VEAgentParameters (@{}, nil) },
    @{ @"name": @"listMarkers", @"description": @"All markers of the film.",
       @"inputSchema": VEAgentParameters (@{}, nil) },
    @{ @"name": @"getSubtitles",
       @"description": @"The subtitles of the film or of a part of it.",
       @"inputSchema": VEAgentParameters (@{
         @"from": from, @"to": to,
         @"limit": VEAgentNumberSchema (@"integer", 1, kMostLines,
           @"The most subtitles to list; 200 without it.") }, nil) } ];
}

#pragma mark - Words

+ (NSString *)kindOfAsset:(VEMediaAsset *)asset
{
  switch (asset.mediaType)
    {
      case VEMediaTypeVideo: return @"video";
      case VEMediaTypeAudio: return @"sound";
      case VEMediaTypeImage: return @"picture";
    }
  return @"video";
}

+ (NSString *)kindOfClip:(VEClip *)clip inProject:(VEProject *)project
{
  return [clip isGap] ? @"gap" : clip.isTitleClip ? @"title"
    : [self kindOfAsset: [project assetWithID: clip.assetID]];
}

+ (NSDictionary *)wordsOfClip:(VEClip *)clip inProject:(VEProject *)project
{
  if ([clip isGap])
    return @{};
  if (clip.isTitleClip)
    return @{ @"filmText": clip.titlePayload[VETitleTextKey] ?: @"" };
  return @{ @"filmText": [project assetWithID: clip.assetID].name ?: @"" };
}

#pragma mark - Describe

+ (NSString *)summaryOfDocument:(VideoDocument *)document
{
  VEProject *project = document.project;
  VETimeline *timeline = project.timeline;
  VEProjectSettings *settings = project.settings;
  NSUInteger titles = 0, overlays = 0, sounds = 0;
  for (VETrack *track in timeline.tracks)
    switch (track.kind)
      {
        case VETrackKindTitles: titles += [track.clips count]; break;
        case VETrackKindOverlay: overlays += [track.clips count]; break;
        case VETrackKindMusic: sounds += [track.clips count]; break;
        case VETrackKindMain: break;
      }
  NSUInteger shots = [timeline.mainTrack.clips count];
  if ([[timeline allClips] count] == 0)
    return [NSString stringWithFormat:
      @"An empty film of %d x %d pixels at %@ frames a second; the media "
      @"library has %@.", settings.width, settings.height,
      VEAgentValue (settings.fps),
      Count ([project.assets count], @"file", @"files")];

  NSMutableArray *parts = [NSMutableArray arrayWithObject:
    [Count (shots, @"clip", @"clips")
      stringByAppendingString: @" on the storyline"]];
  if (overlays > 0)
    [parts addObject:
      [NSString stringWithFormat: @"%lu above it", (unsigned long)overlays]];
  if (titles > 0)
    [parts addObject: Count (titles, @"title", @"titles")];
  if (sounds > 0)
    [parts addObject:
      Count (sounds, @"clip of sound", @"clips of sound")];
  if ([project.subtitles count] > 0)
    [parts addObject:
      Count ([project.subtitles count], @"subtitle", @"subtitles")];
  double length = [timeline totalDuration];
  return [NSString stringWithFormat:
    @"A film of %@ seconds (%@), %d x %d pixels at %@ frames a second: %@.",
    VEAgentNumberText (length, 1),
    [VETimecode stringFromSeconds: length fps: settings.fps],
    settings.width, settings.height, VEAgentValue (settings.fps),
    [parts componentsJoinedByString: @", "]];
}

+ (NSDictionary *)answerForTrack:(VETrack *)track
                      inTimeline:(VETimeline *)timeline
{
  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"id": track.uniqueID, @"name": [timeline nameForTrack: track],
       @"kind": VEAgentTrackKindName (track.kind) }];
  if (track.muted)
    answer[@"muted"] = @YES;
  if (track.hidden)
    answer[@"hidden"] = @YES;
  if (track.soloed)
    answer[@"soloed"] = @YES;
  if (track.gain != 1.0)
    answer[@"gain"] = VEAgentValue (track.gain);
  if (track.pan != 0.0)
    answer[@"pan"] = VEAgentValue (track.pan);
  return answer;
}

+ (NSDictionary *)answerForMarker:(VETimelineMarker *)marker
{
  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"id": marker.uniqueID, @"time": VEAgentTime (marker.time),
       @"filmText": marker.label ?: @"" }];
  NSString *color = marker.serializedRepresentation[@"color"];
  if ([color isKindOfClass: [NSString class]])
    answer[@"color"] = color;
  return answer;
}

+ (id)describe:(NSDictionary *)params document:(VideoDocument *)document
         error:(NSError **)error
{
  (void)params;
  (void)error;
  VEProject *project = document.project;
  VETimeline *timeline = project.timeline;
  VEProjectSettings *settings = project.settings;
  double length = [timeline totalDuration];
  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"summary": [self summaryOfDocument: document],
       @"saved":
         [document fileURL] != nil && ![document isDocumentEdited] ? @YES : @NO,
       @"length": VEAgentTime (length),
       @"frame": @{ @"width": @(settings.width), @"height": @(settings.height),
                    @"rate": VEAgentValue (settings.fps) } }];

  NSMutableArray *tracks = [NSMutableArray array];
  for (VETrack *track in [timeline tracksInDisplayOrder])
    {
      NSMutableDictionary *entry = [NSMutableDictionary
        dictionaryWithDictionary: [self answerForTrack: track
                                            inTimeline: timeline]];
      entry[@"clips"] = @([track.clips count]);
      if ([track.clips count] > 0)
        entry[@"end"] = VEAgentTime ([track lastClipEnd]);
      [tracks addObject: entry];
    }
  answer[@"tracks"] = tracks;

  NSMutableDictionary *media = [NSMutableDictionary dictionary];
  NSUInteger unused = 0;
  for (VEMediaAsset *asset in project.assets)
    {
      NSString *kind = [self kindOfAsset: asset];
      media[kind] = @([media[kind] integerValue] + 1);
      unused += [project timelineReferencesAsset: asset.uniqueID] ? 0 : 1;
    }
  media[@"files"] = @([project.assets count]);
  media[@"unused"] = @(unused);
  answer[@"media"] = media;

  NSArray *markers = [timeline markersInTimeOrder];
  NSMutableArray *few = [NSMutableArray array];
  for (VETimelineMarker *marker in First (markers, kFewMarkers))
    [few addObject: [self answerForMarker: marker]];
  answer[@"markers"] = few;
  if ([markers count] > [few count])
    answer[@"markersLeftOut"] = @([markers count] - [few count]);
  answer[@"subtitles"] = @([project.subtitles count]);

  NSArray *selected =
    [[document.timelineController timelineView] selectedClipIDs] ?: @[];
  answer[@"playhead"] =
    VEAgentTime ([document.timelineController playheadTime]);
  answer[@"playing"] = @([document.viewerController isPlaying]);
  answer[@"selection"] = First (selected, kFewIDs);
  if ([selected count] > kFewIDs)
    answer[@"selectionLeftOut"] = @([selected count] - kFewIDs);

  NSArray *problems = [self unfinishedInProject: project];
  answer[@"unfinished"] = First (problems, kFewProblems);
  if ([problems count] > kFewProblems)
    answer[@"unfinishedLeftOut"] = @([problems count] - kFewProblems);
  return answer;
}

#pragma mark - Timeline

/* A clip in short: what is not said is as it always is. */
+ (NSDictionary *)briefOfClip:(VEClip *)clip inProject:(VEProject *)project
{
  VEMediaAsset *asset = clip.isTitleClip ? nil
    : [project assetWithID: clip.assetID];
  NSMutableDictionary *brief = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"id": clip.uniqueID, @"kind": [self kindOfClip: clip
                                             inProject: project],
       @"start": VEAgentTime (clip.timelineStart),
       @"end": VEAgentTime (clip.timelineEnd) }];
  [brief addEntriesFromDictionary: [self wordsOfClip: clip
                                           inProject: project]];
  if (asset != nil && asset.mediaType != VEMediaTypeImage)
    {
      brief[@"in"] = VEAgentTime (clip.sourceIn);
      if (!clip.isFrozen)
        brief[@"out"] = VEAgentTime (clip.sourceOut);
    }
  if (asset != nil && !asset.fileExists)
    brief[@"missing"] = @YES;
  if (clip.isFrozen)
    brief[@"frozen"] = @YES;
  if (clip.speed != 1.0 && !clip.isFrozen)
    brief[@"speed"] = VEAgentValue (clip.speed);
  if (clip.isReversed)
    brief[@"reversed"] = @YES;
  if (clip.muted)
    brief[@"muted"] = @YES;
  if (clip.volume != 1.0)
    brief[@"volume"] = VEAgentValue (clip.volume);
  if (clip.opacity != 1.0)
    brief[@"opacity"] = VEAgentValue (clip.opacity);

  NSMutableArray *effects = [NSMutableArray array];
  for (VEEffect *effect in clip.effects)
    [effects addObject: effect.effectID];
  for (VEAudioEffect *effect in clip.audioEffects)
    [effects addObject: [VEAudioEffect effectIDForType: effect.effectType]];
  if ([effects count] > 0)
    brief[@"effects"] = effects;
  NSMutableArray *moving = [NSMutableArray array];
  for (NSString *property in VEAgentKeyframeProperties ())
    if (!VEAgentKeyframesOfClip (clip, property).isEmpty)
      [moving addObject: property];
  if ([moving count] > 0)
    brief[@"keyframes"] = moving;
  NSDictionary *begins = clip.transitionIn == nil ? nil
    : [self answerForTransitionAtEdge: VETransitionEdgeIn ofClip: clip
                           inTimeline: project.timeline];
  NSDictionary *ends = [self answerForTransitionAtEdge: VETransitionEdgeOut
    ofClip: clip inTimeline: project.timeline];
  if (begins != nil)
    brief[@"transitionIn"] = begins;
  if (ends != nil)
    brief[@"transitionOut"] = ends;
  return brief;
}

+ (id)getTimeline:(NSDictionary *)params document:(VideoDocument *)document
            error:(NSError **)error
{
  /* The other lists are here, too, because an assistant is offered few
   * tools. Their own methods refuse what does not fit them. */
  NSDictionary *others = @{ @"media": @"listMedia",
    @"markers": @"listMarkers", @"subtitles": @"getSubtitles" };
  NSString *other = params[@"what"] == nil ? nil : others[params[@"what"]];
  NSMutableDictionary *rest =
    [NSMutableDictionary dictionaryWithDictionary: params];
  [rest removeObjectForKey: @"what"];
  if (other != nil || rest[@"clip"] != nil)
    return [self callMethod: other ?: @"getClip" params: rest
                   document: document error: error];

  VEProject *project = document.project;
  VETimeline *timeline = project.timeline;
  double from = 0.0, to = 0.0;
  if (([timeline totalDuration] > 0.0 || [rest count] > 0)
      && ![self range: &from to: &to ofParams: params document: document
                error: error])
    return nil;

  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (VEClip *clip in [timeline allClips])
    if (clip.timelineStart < to && clip.timelineEnd > from)
      [clips addObject: clip];
  [clips sortUsingComparator: ^NSComparisonResult (VEClip *a, VEClip *b) {
    return [@(a.timelineStart) compare: @(b.timelineStart)];
  }];
  NSUInteger limit = params[@"limit"] == nil ? kClips
    : [params[@"limit"] unsignedIntegerValue];
  NSArray<VEClip *> *shown = First (clips, limit);
  NSSet *shownIDs = [NSSet setWithArray: [shown valueForKey: @"uniqueID"]];

  NSMutableArray *tracks = [NSMutableArray array];
  for (VETrack *track in [timeline tracksInDisplayOrder])
    {
      NSMutableArray *briefs = [NSMutableArray array];
      for (VEClip *clip in track.clips)
        if ([shownIDs containsObject: clip.uniqueID])
          [briefs addObject: [self briefOfClip: clip inProject: project]];
      NSMutableDictionary *entry = [NSMutableDictionary
        dictionaryWithDictionary: [self answerForTrack: track
                                            inTimeline: timeline]];
      entry[@"clips"] = briefs;
      [tracks addObject: entry];
    }
  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"from": VEAgentTime (from), @"to": VEAgentTime (to),
       @"length": VEAgentTime ([timeline totalDuration]),
       @"tracks": tracks }];
  if ([clips count] > [shown count])
    answer[@"leftOut"] = @{ @"clips": @([clips count] - [shown count]),
      @"from": VEAgentTime (clips[[shown count]].timelineStart) };
  return answer;
}

#pragma mark - Lists

+ (id)listMedia:(NSDictionary *)params document:(VideoDocument *)document
          error:(NSError **)error
{
  (void)params;
  (void)error;
  NSCountedSet *uses = [NSCountedSet set];
  for (VEClip *clip in [document.project.timeline allClips])
    if (!clip.isTitleClip)
      [uses addObject: clip.assetID];
  NSMutableArray *media = [NSMutableArray array];
  for (VEMediaAsset *asset in document.project.assets)
    {
      NSMutableDictionary *entry = [NSMutableDictionary
        dictionaryWithDictionary: @{ @"id": asset.uniqueID,
          @"kind": [self kindOfAsset: asset], @"filmText": asset.name ?: @"",
          @"filmPath": [asset.fileURL path] ?: @"",
          @"clips": @([uses countForObject: asset.uniqueID]) }];
      if (asset.mediaType != VEMediaTypeImage)
        entry[@"length"] = VEAgentTime (asset.durationSeconds);
      if (asset.mediaType != VEMediaTypeAudio)
        {
          entry[@"width"] = @(asset.width);
          entry[@"height"] = @(asset.height);
        }
      if (asset.mediaType == VEMediaTypeVideo)
        {
          entry[@"rate"] = VEAgentValue (asset.framesPerSecond);
          entry[@"sound"] = @(asset.hasAudio);
        }
      if (!asset.fileExists)
        entry[@"missing"] = @YES;
      [media addObject: entry];
    }
  return @{ @"media": media };
}

+ (id)listMarkers:(NSDictionary *)params document:(VideoDocument *)document
            error:(NSError **)error
{
  (void)params;
  (void)error;
  NSMutableArray *markers = [NSMutableArray array];
  for (VETimelineMarker *marker in
         [document.project.timeline markersInTimeOrder])
    [markers addObject: [self answerForMarker: marker]];
  return @{ @"markers": markers };
}

+ (id)getSubtitles:(NSDictionary *)params document:(VideoDocument *)document
             error:(NSError **)error
{
  double from = 0.0, to = 0.0;
  BOOL part = params[@"from"] != nil || params[@"to"] != nil;
  if (part && ![self range: &from to: &to ofParams: params document: document
                     error: error])
    return nil;
  NSMutableArray *lines = [NSMutableArray array];
  for (VESubtitle *line in document.project.subtitles)
    if (!part || (line.startTime < to && line.endTime > from))
      [lines addObject: @{ @"id": line.uniqueID,
                           @"start": VEAgentTime (line.startTime),
                           @"end": VEAgentTime (line.endTime),
                           @"filmText": line.text ?: @"" }];
  NSUInteger limit = params[@"limit"] == nil ? kLines
    : [params[@"limit"] unsignedIntegerValue];
  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"subtitles": First (lines, limit) }];
  if ([lines count] > limit)
    answer[@"leftOut"] = @{ @"subtitles": @([lines count] - limit),
                            @"from": lines[limit][@"start"] };
  return answer;
}

@end
