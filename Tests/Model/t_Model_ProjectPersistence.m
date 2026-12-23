/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEProject persistence: versioned XML plist
 * write/read round trip with field equality, plus the media-library rule
 * that removing a referenced asset must fail unless forced (SPEC 6, 30). */

#import <Foundation/Foundation.h>
#import <unistd.h>
#import "Testing.h"
#import "../../Model/VEProject.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEEffect.h"
#import "../../Model/VEKeyframes.h"

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-9) && (v_ < w_ + 1e-9), \
            "%s (got %.12f want %.12f)", desc, v_, w_); } while (0)

static VEMediaAsset *assetNamed(NSString *name, VEMediaType type)
{
  VEMediaAsset *a = [VEMediaAsset new];
  a.uniqueID = [NSString stringWithFormat: @"ASSET-%@", name];
  a.name = name;
  a.mediaType = type;
  a.fileURL = [NSURL fileURLWithPath:
                 [NSString stringWithFormat: @"/media/%@.dat", name]];
  if (type == VEMediaTypeVideo)
    {
      a.durationSeconds = 30.0;
      a.width = 1280;
      a.height = 720;
      a.framesPerSecond = 25.0;
      a.hasAudio = YES;
      a.audioSampleRate = 44100;
      a.audioChannels = 2;
    }
  else if (type == VEMediaTypeImage)
    {
      a.width = 4000;
      a.height = 3000;
    }
  else
    {
      a.durationSeconds = 120.0;
      a.hasAudio = YES;
      a.audioSampleRate = 48000;
      a.audioChannels = 2;
    }
  return a;
}

static NSString *tempProjectPath(void)
{
  /* unique per process so parallel test runs cannot collide */
  return [NSTemporaryDirectory()
           stringByAppendingFormat:
             @"ve-model-persist-%d.plist", (int)getpid()];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  NSString *path = tempProjectPath();
  [[NSFileManager defaultManager] removeItemAtPath: path error: nil];

  /* --- build a fully featured project --- */
  VEProject *p = [VEProject new];
  p.settings.fps = 25.0;
  p.settings.width = 1280;
  p.settings.height = 720;

  VEMediaAsset *video = assetNamed(@"video", VEMediaTypeVideo);
  VEMediaAsset *photo = assetNamed(@"photo", VEMediaTypeImage);
  VEMediaAsset *song = assetNamed(@"song", VEMediaTypeAudio);
  [p addAsset: video];
  [p addAsset: photo];
  [p addAsset: song];

  VEClip *c1 = [VEClip new];
  c1.assetID = video.uniqueID;
  c1.sourceIn = 2.0;
  c1.sourceOut = 12.0;
  VEClip *c2 = [VEClip new];
  c2.assetID = photo.uniqueID;
  c2.timelineStart = 10.0;
  c2.sourceOut = 4.0;   /* images encode display duration this way */
  [p.timeline appendClipsToMain: @[ c1, c2 ]];

  VEClip *music = [VEClip new];
  music.assetID = song.uniqueID;
  music.sourceOut = 20.0;
  music.timelineStart = 0.0;
  [[p.timeline trackForKind: VETrackKindMusic] addClip: music];

  VEClip *title = [VEClip titleClipWithText: @"Opening" durationSeconds: 3.0];
  title.timelineStart = 0.0;
  [[p.timeline trackForKind: VETrackKindTitles] addClip: title];

  /* --- write to disk as XML plist --- */
  {
    NSURL *url = [NSURL fileURLWithPath: path];
    NSError *err = nil;
    BOOL ok = [p writeToURL: url error: &err];
    PASS(ok == YES, "writeToURL succeeds");
    PASS(err == nil, "no error reported on successful write");

    NSData *bytes = [NSData dataWithContentsOfFile: path];
    PASS(bytes != nil && [bytes length] > 0, "file exists and is non-empty");
    NSString *head =
      [[[NSString alloc] initWithData: [bytes subdataWithRange:
                                         NSMakeRange(0, 5)]
                             encoding: NSUTF8StringEncoding] autorelease];
    PASS([head isEqualToString: @"<?xml"],
         "file is XML format, not binary");

    id raw = nil;
    raw = [NSPropertyListSerialization
            propertyListWithData: bytes
            options: NSPropertyListImmutable
            format: NULL
            error: NULL];
    PASS([raw isKindOfClass: [NSDictionary class]],
         "file parses to a dictionary");
    NSNumber *version = [(NSDictionary *)raw
                          objectForKey: kVEProjectVersionKey];
    PASS(version != nil && [version intValue] == kVEProjectVersion,
         "version key present and equal to %ld",
         (long)kVEProjectVersion);
  }

  /* --- read back and compare key fields --- */
  {
    NSURL *url = [NSURL fileURLWithPath: path];
    NSError *err = nil;
    VEProject *back = [VEProject projectWithURL: url error: &err];
    PASS(back != nil, "projectWithURL loads the saved file");
    PASS(err == nil, "no error on successful load");

    PASS(EQ(back.settings.fps, 25.0), "fps survives save/load");
    PASS(back.settings.width == 1280 && back.settings.height == 720,
         "resolution survives save/load");

    PASS([back.assets count] == 3, "all three assets restored");
    VEMediaAsset *v = [back assetWithID: video.uniqueID];
    PASS(v != nil, "video asset findable after load");
    PASS(v.mediaType == VEMediaTypeVideo, "asset type restored");
    PASS([v.name isEqual: @"video"], "asset name restored");
    PASS(EQ(v.durationSeconds, 30.0), "asset duration restored");
    PASS([[v.fileURL path] isEqual: @"/media/video.dat"],
         "asset URL restored");
    PASS(EQ(v.framesPerSecond, 25.0), "asset fps restored");
    PASS(v.hasAudio == YES && v.audioSampleRate == 44100,
         "asset audio info restored");

    NSArray<VEClip *> *m = back.timeline.mainTrack.clips;
    PASS([m count] == 2, "main storyline restored");
    PASS_NEAR(m[0].sourceIn, 2.0, "clip sourceIn restored");
    PASS_NEAR(m[0].sourceOut, 12.0, "clip sourceOut restored");
    PASS_NEAR(m[1].timelineStart, 10.0, "image clip start restored");
    PASS_NEAR([m[1] timelineDuration], 4.0,
              "image display duration restored");

    PASS([[[back.timeline clipWithID: title.uniqueID] titlePayload]
          isEqual: title.titlePayload],
         "title payload restored exactly");

    PASS([[back.timeline trackForKind: VETrackKindMusic].clips count] == 1,
         "music track restored");
    /* music runs 0..20 past the main line ending at 14 */
    PASS_NEAR(back.timeline.totalDuration, 20.0,
              "timeline duration consistent after load");

    /* mutating the loaded copy must not touch the original */
    [back.assets removeObject: v];
    PASS([p assetWithID: video.uniqueID] != nil,
         "loaded project is independent of the in-memory one");
  }

  /* --- error paths on load --- */
  {
    NSURL *missing = [NSURL fileURLWithPath:
                        @"/nonexistent/ve-no-such-project.plist"];
    NSError *err = nil;
    VEProject *none = [VEProject projectWithURL: missing error: &err];
    PASS(none == nil, "loading a missing file returns nil");
    PASS(err != nil, "loading failure produces an error object");
  }

  /* --- removing referenced assets is refused --- */
  {
    NSError *err = nil;
    BOOL ok = [p removeAsset: video.uniqueID error: &err];
    PASS(ok == NO, "removing an asset used by main clips fails");
    PASS(err != nil, "refusal carries an error for the UI layer");
    PASS([p assetWithID: video.uniqueID] != nil,
         "referenced asset stays in the library");

    ok = [p removeAsset: title.uniqueID error: &err];
    PASS(ok == YES || ok == NO,
         "call with unknown id completes without raising");

    /* forced removal also drops dependent clips so nothing dangles */
    NSUInteger clipsBefore = [p.timeline.allClips count];
    ok = [p forceRemoveAsset: video.uniqueID];
    PASS(ok == YES, "forced removal succeeds");
    PASS([p assetWithID: video.uniqueID] == nil,
         "forced removal really removes the asset");
    PASS([p.timeline.allClips count] < clipsBefore,
         "forced removal drops clips that referenced it");
    PASS([p.timeline clipWithID: c1.uniqueID] == nil,
         "the referencing clip is gone from the timeline");
  }

  /* --- removing unreferenced assets works normally --- */
  {
    VEProject *q = [VEProject new];
    VEMediaAsset *used = assetNamed(@"used", VEMediaTypeVideo);
    VEMediaAsset *spare = assetNamed(@"spare", VEMediaTypeImage);
    [q addAsset: used];
    [q addAsset: spare];
    VEClip *c = [VEClip new];
    c.assetID = used.uniqueID;
    [q.timeline appendClipsToMain: @[ c ]];

    NSError *err = nil;
    BOOL ok = [q removeAsset: spare.uniqueID error: &err];
    PASS(ok == YES && err == nil,
         "unreferenced asset removal succeeds without error");
    PASS([q.assets count] == 1, "library shrank by one");
    PASS([q assetWithID: spare.uniqueID] == nil, "asset really gone");
  }

  [[NSFileManager defaultManager] removeItemAtPath: path error: nil];

  /* --- the file format says which version it is --- */
  {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-version-%d.veproject", (int)getpid()]];
    NSURL *url = [NSURL fileURLWithPath: path];

    /* A project from a newer VideoEdit is refused rather than read
     * half way and saved back without what it carried. */
    NSMutableDictionary *future =
      [NSMutableDictionary dictionaryWithDictionary:
        [[[[VEProject alloc] init] autorelease] plistRepresentation]];
    future[@"project-version"] = @(kVEProjectVersion + 1);
    [future writeToFile: path atomically: YES];
    NSError *error = nil;
    PASS([VEProject projectWithURL: url error: &error] == nil
         && error != nil,
         "a project from a newer version is refused (%s)",
         error ? [[error localizedDescription] UTF8String] : "-");

    /* Something that is a property list but not a project is not one. */
    [@{ @"hello": @"world" } writeToFile: path atomically: YES];
    error = nil;
    PASS([VEProject projectWithURL: url error: &error] == nil
         && error != nil,
         "and neither is any other property list");

    /* A file that a full disk or a broken copy left behind says what it is
     * not, with the parser's words kept for the details. */
    for (NSString *text in @[ @"", @"<plist version=\"1.0\"><dict>" ])
      {
        [text writeToFile: path atomically: YES
                 encoding: NSUTF8StringEncoding error: NULL];
        error = nil;
        PASS([VEProject projectWithURL: url error: &error] == nil
             && [[error domain] isEqual: VEProjectErrorDomain]
             && [[error userInfo] objectForKey: NSUnderlyingErrorKey] != nil,
             "a damaged file is not a project (%s)",
             error ? [[error localizedDescription] UTF8String] : "-");
      }

    /* What this version wrote opens. */
    VEProject *mine = [[[VEProject alloc] init] autorelease];
    PASS([mine writeToURL: url error: NULL], "a project of this version saves");
    error = nil;
    VEProject *back = [VEProject projectWithURL: url error: &error];
    PASS(back != nil, "and opens again (%s)",
         error ? [[error localizedDescription] UTF8String] : "-");
    [back release];

    [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  }

  /* --- settings a file does not have, or that make no sense --- */
  {
    VEProject *old = [VEProject projectWithPlist:
      @{ @"settings": @{ @"fps": @25.0, @"width": @0 } }];
    PASS(EQ(old.settings.fps, 25.0), "what the file says is used");
    PASS(old.settings.width == 1920 && old.settings.height == 1080,
         "a project never opens without a frame size");
    PASS(EQ(old.settings.defaultImageDuration, 5.0),
         "a missing photo duration is the usual one, not zero");
    PASS(old.settings.videoBitrate == 8000 && old.settings.gopSize == 12,
         "and the export settings are usable");
    [old release];
  }

  /* --- corrected words, also in a build that cannot recognize speech --- */
  {
    NSDictionary *words = @{ @"asset": @{ @"1200": @"Gershwin" } };
    VEProject *project = [VEProject new];
    project.spokenCorrections = words;
    VEProject *back = [VEProject projectWithPlist: [project plistRepresentation]];
    VEProject *again = [VEProject projectWithPlist: [back plistRepresentation]];
    PASS_EQUAL(again.spokenCorrections, words,
               "words that the user corrected stay in the project");
    [again release];
    [back release];
    [project release];
  }

  [arp release];
  return 0;
}
