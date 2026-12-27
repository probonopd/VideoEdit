/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProjectTemplate.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETrack.h"

@implementation VETemplateTrack

+ (instancetype)trackWithName:(NSString *)name
                         kind:(VETrackKind)kind
                     trackType:(VETemplateTrackType)trackType
{
  VETemplateTrack *t = [[self alloc] init];
  t.name = name;
  t.kind = kind;
  t.trackType = trackType;
  return t;
}

- (id)copyWithZone:(NSZone *)zone
{
  VETemplateTrack *copy = [[VETemplateTrack allocWithZone: zone] init];
  copy.name = _name;
  copy.kind = _kind;
  copy.trackType = _trackType;
  return copy;
}

@end

@implementation VEProjectTemplate
{
  NSMutableArray<VETemplateTrack *> *_tracks;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _tracks = [NSMutableArray new];
    }
  return self;
}

- (NSArray<VETemplateTrack *> *)tracks
{
  return [_tracks copy];
}

- (void)addTrack:(VETemplateTrack *)track
{
  if (track != nil)
    [_tracks addObject: track];
}

- (VEProject *)newProject
{
  VEProject *project = [[VEProject alloc] init];

  project.settings.fps = _fps;
  project.settings.width = _width;
  project.settings.height = _height;
  project.settings.defaultImageDuration = _defaultImageDuration;

  /* A new timeline already has one track of each kind; the first template
   * track of a kind describes that track and only further ones are added,
   * otherwise every template would show a second, dead storyline row. */
  NSMutableSet *describedDefaults = [NSMutableSet set];
  for (VETemplateTrack *tt in _tracks)
    {
      VETrackMediaType mediaType = (tt.trackType == VETemplateTrackTypeVideo)
                                   ? VETrackMediaTypeVideo
                                   : VETrackMediaTypeAudio;
      VETrack *existing = [project.timeline trackForKind: tt.kind];
      if (existing != nil
          && ![describedDefaults containsObject: existing.uniqueID])
        {
          existing.mediaType = mediaType;
          [describedDefaults addObject: existing.uniqueID];
        }
      else
        [project.timeline addTrackOfKind: tt.kind mediaType: mediaType];
    }

  return project;
}

- (id)copyWithZone:(NSZone *)zone
{
  VEProjectTemplate *copy = [[VEProjectTemplate allocWithZone: zone] init];
  copy.templateID = _templateID;
  copy.name = _name;
  copy.templateDescription = _templateDescription;
  copy.thumbnailName = _thumbnailName;
  copy.fps = _fps;
  copy.width = _width;
  copy.height = _height;
  copy.defaultImageDuration = _defaultImageDuration;
  for (VETemplateTrack *t in _tracks)
    [copy addTrack: [t copyWithZone: zone]];
  return copy;
}

+ (NSArray<VEProjectTemplate *> *)builtInTemplates
{
  NSMutableArray *templates = [NSMutableArray array];

  VEProjectTemplate *blank = [[VEProjectTemplate alloc] init];
  blank.templateID = @"blank";
  blank.name = @"Widescreen";
  blank.templateDescription = @"For televisions, computers and video sites";
  blank.thumbnailName = @"template_blank";
  blank.fps = 30.0;
  blank.width = 1920;
  blank.height = 1080;
  blank.defaultImageDuration = 5.0;
  [blank addTrack:[VETemplateTrack trackWithName:@"V1" kind:VETrackKindMain trackType:VETemplateTrackTypeVideo]];
  [blank addTrack:[VETemplateTrack trackWithName:@"A1" kind:VETrackKindMusic trackType:VETemplateTrackTypeAudio]];
  [templates addObject: blank];

  VEProjectTemplate *socialMedia = [[VEProjectTemplate alloc] init];
  socialMedia.templateID = @"social-9-16";
  socialMedia.name = @"Vertical";
  socialMedia.templateDescription = @"For phones: shorts, reels and stories";
  socialMedia.thumbnailName = @"template_social";
  socialMedia.fps = 30.0;
  socialMedia.width = 1080;
  socialMedia.height = 1920;
  socialMedia.defaultImageDuration = 5.0;
  [socialMedia addTrack:[VETemplateTrack trackWithName:@"V1" kind:VETrackKindMain trackType:VETemplateTrackTypeVideo]];
  [socialMedia addTrack:[VETemplateTrack trackWithName:@"A1" kind:VETrackKindMusic trackType:VETemplateTrackTypeAudio]];
  [templates addObject: socialMedia];

  VEProjectTemplate *youtubeIntro = [[VEProjectTemplate alloc] init];
  youtubeIntro.templateID = @"youtube-intro";
  youtubeIntro.name = @"Intro";
  youtubeIntro.templateDescription = @"A short opening, in which a photo stays for 15 seconds";
  youtubeIntro.thumbnailName = @"template_youtube";
  youtubeIntro.fps = 30.0;
  youtubeIntro.width = 1920;
  youtubeIntro.height = 1080;
  youtubeIntro.defaultImageDuration = 15.0;
  [youtubeIntro addTrack:[VETemplateTrack trackWithName:@"V1" kind:VETrackKindMain trackType:VETemplateTrackTypeVideo]];
  [youtubeIntro addTrack:[VETemplateTrack trackWithName:@"V2" kind:VETrackKindOverlay trackType:VETemplateTrackTypeVideo]];
  [youtubeIntro addTrack:[VETemplateTrack trackWithName:@"A1" kind:VETrackKindMusic trackType:VETemplateTrackTypeAudio]];
  [templates addObject: youtubeIntro];

  VEProjectTemplate *presentation = [[VEProjectTemplate alloc] init];
  presentation.templateID = @"presentation-16-9";
  presentation.name = @"Presentation";
  presentation.templateDescription = @"With a track for pictures and logos over the film, and one for titles";
  presentation.thumbnailName = @"template_presentation";
  presentation.fps = 30.0;
  presentation.width = 1920;
  presentation.height = 1080;
  presentation.defaultImageDuration = 10.0;
  [presentation addTrack:[VETemplateTrack trackWithName:@"V1" kind:VETrackKindMain trackType:VETemplateTrackTypeVideo]];
  [presentation addTrack:[VETemplateTrack trackWithName:@"V2" kind:VETrackKindOverlay trackType:VETemplateTrackTypeVideo]];
  [presentation addTrack:[VETemplateTrack trackWithName:@"A1" kind:VETrackKindMusic trackType:VETemplateTrackTypeAudio]];
  [presentation addTrack:[VETemplateTrack trackWithName:@"A2" kind:VETrackKindTitles trackType:VETemplateTrackTypeVideo]];
  [templates addObject: presentation];

  return templates;
}

+ (VEProjectTemplate *)templateWithID:(NSString *)templateID
{
  for (VEProjectTemplate *t in [self builtInTemplates])
    {
      if ([t.templateID isEqualToString: templateID])
        return t;
    }
  return nil;
}

@end
