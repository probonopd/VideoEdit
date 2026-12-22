/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A file that is gone or cannot be read takes only its own clip out of
 * the film: a picture with its name stands there, silent, and everything
 * else plays. An export would write that picture into the film, so it
 * says which files are missing instead.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEEffect.h"
#import "../../Model/VEEffectCatalog.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

enum { W = 320, H = 180 };

static VEClip *clipOf(VEProject *project, NSString *path)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.name = [path lastPathComponent];
  asset.durationSeconds = 4.0;
  asset.hasAudio = YES;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = 1.0;
  clip.sourceOut = 3.0;
  return clip;
}

/* A file of its own that a test can take away. */
static NSString *copyOf(NSString *path, NSString *name)
{
  NSString *copy =
    [VETestFixtureDir() stringByAppendingPathComponent: name];
  [[NSFileManager defaultManager] removeItemAtPath: copy error: NULL];
  if (![[NSFileManager defaultManager] copyItemAtPath: path toPath: copy
                                                error: NULL])
    exit(2);
  return copy;
}

static VEProject *newProject(void)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = W;
  project.settings.height = H;
  return project;
}

static double brightestOf(NSData *picture)
{
  const unsigned char *p = [picture bytes];
  int brightest = 0;
  for (NSUInteger i = 0; i < [picture length]; i++)
    brightest = MAX(brightest, p[i]);
  return brightest;
}

/* The file's clip is the second of three; other says how it is broken. */
static void check(const char *what, NSString *path, void (^broken)(VEClip *))
{
  VEProject *project = newProject();
  VEClip *a = clipOf(project, VETestCornersMP4());
  VEClip *b = clipOf(project, path);
  VEClip *c = clipOf(project, VETestToneMP4());
  broken(b);
  [project.timeline appendClipsToMain: @[ a, b, c ]];

  VEProject *plain = newProject();
  VEClip *plainA = clipOf(plain, VETestCornersMP4());
  VEClip *plainC = clipOf(plain, VETestToneMP4());
  [plain.timeline appendClipsToMain: @[ plainA, plainC ]];

  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  VEMLTEngine *whole = [[VEMLTEngine new] autorelease];
  NSError *error = nil;
  PASS([engine synchronizeWithProject: project error: &error],
       "%s: there is a film (%s)", what,
       error ? error.localizedDescription.UTF8String : "-");
  [whole synchronizeWithProject: plain error: NULL];
  PASS(fabs([engine duration] - 6.0) < 0.01, "%s: of the right length (%.2f)",
       what, [engine duration]);
  PASS(VETestPictureDifference(VETestEnginePicture(engine, 1.0, W, H),
                               VETestEnginePicture(whole, 1.0, W, H)) < 0.5
       && VETestPictureDifference(VETestEnginePicture(engine, 5.0, W, H),
                                  VETestEnginePicture(whole, 3.0, W, H)) < 0.5,
       "%s: the clips around it are as they were", what);

  NSData *placeholder = VETestEnginePicture(engine, 3.0, W, H);
  PASS(brightestOf(placeholder) > 150.0,
       "%s: something is written in its place (%.0f)", what,
       brightestOf(placeholder));
  VETestSound sound = VETestEngineSound(engine, 0.0, 6.0, 0);
  VETestSound silent = VETestPartOfSound(sound, 2.2, 1.6);
  VETestSound heard = VETestPartOfSound(sound, 4.2, 1.6);
  PASS(sound.count > 0 && VETestLevel(silent) < 0.001
       && VETestLevel(heard) > 0.1,
       "%s: it is silent and the next clip is not (%.3f, %.3f)", what,
       VETestLevel(silent), VETestLevel(heard));
  VETestFreeSound(silent);
  VETestFreeSound(heard);
  VETestFreeSound(sound);

  NSArray<NSString *> *clips = [engine clipIDsWithoutMedia];
  PASS([clips isEqual: @[ b.uniqueID ]], "%s: the clip is named (%d)", what,
       (int)[clips count]);
  PASS([[whole clipIDsWithoutMedia] count] == 0,
       "%s: and no clip of a film that has all its files", what);

  error = nil;
  NSString *xml = [VEMLTEngine exportXMLStringForProject: project
                                                   width: W height: H
                                                     fps: 25.0 error: &error];
  NSString *said = error.localizedDescription;
  PASS(xml == nil && error.code == VEMediaEngineErrorMissingMedia
       && [said rangeOfString: [path lastPathComponent]].location
            != NSNotFound
       && [said rangeOfString: @"corners.mp4"].location == NSNotFound,
       "%s: the export names the file (%s)", what,
       said ? said.UTF8String : "-");
}

/* The film comes back when the file does. */
static void checkReturn(void)
{
  NSString *path = copyOf(VETestGreyMP4(), @"away.mp4");
  NSString *elsewhere = [path stringByAppendingString: @".moved"];
  VEProject *project = newProject();
  [project.timeline appendClipsToMain: @[ clipOf(project, path) ]];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  NSData *before = VETestEnginePicture(engine, 1.0, W, H);
  rename([path fileSystemRepresentation], [elsewhere fileSystemRepresentation]);
  [engine projectDidChange];
  PASS([[engine clipIDsWithoutMedia] count] == 1,
       "a file that goes while the project is open is noticed");
  rename([elsewhere fileSystemRepresentation], [path fileSystemRepresentation]);
  [engine projectDidChange];
  PASS([[engine clipIDsWithoutMedia] count] == 0
       && VETestPictureDifference(before,
            VETestEnginePicture(engine, 1.0, W, H)) < 0.5,
       "and is back in the film when it returns");
}

static void checkOtherTracks(void)
{
  VEProject *project = newProject();
  [project.timeline appendClipsToMain:
    @[ clipOf(project, VETestCornersMP4()) ]];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  NSData *before = VETestEnginePicture(engine, 1.0, W, H);

  VETrack *music = [project.timeline trackForKind: VETrackKindMusic];
  VEClip *lost = clipOf(project, @"/nowhere/music.wav");
  [music addClip: lost];
  [engine projectDidChange];
  PASS(VETestPictureDifference(before,
         VETestEnginePicture(engine, 1.0, W, H)) < 0.1,
       "missing music does not show in the picture");
  PASS([[engine clipIDsWithoutMedia] isEqual: @[ lost.uniqueID ]],
       "but its clip is named");

  /* Sound taken from a shot is a clip of the shot's file. */
  [music removeClip: lost];
  [music addClip: clipOf(project, VETestToneMP4())];
  [engine projectDidChange];
  PASS(VETestPictureDifference(before,
         VETestEnginePicture(engine, 1.0, W, H)) < 0.1,
       "nor does a film whose sound alone is used");

  VEClip *orphan = clipOf(project, VETestToneMP4());
  orphan.assetID = @"unknown";
  [[project.timeline trackForKind: VETrackKindOverlay] addClip: orphan];
  [engine projectDidChange];
  PASS([[engine clipIDsWithoutMedia] isEqual: @[ orphan.uniqueID ]]
       && [engine duration] > 1.9,
       "a clip whose media the project does not know is named as well");
}

/* A colour table is a file too. */
static void checkEffectFile(void)
{
  VEProject *project = newProject();
  VEClip *clip = clipOf(project, VETestCornersMP4());
  [project.timeline appendClipsToMain: @[ clip ]];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  NSData *before = VETestEnginePicture(engine, 1.0, W, H);

  VEEffect *table = [VEEffectCatalog freshEffectWithID: @"lut"];
  table.filePath = @"/nowhere/look.cube";
  [clip.effects addObject: table];
  [engine projectDidChange];
  PASS([engine duration] > 1.9
       && VETestPictureDifference(before,
            VETestEnginePicture(engine, 1.0, W, H)) < 0.1
       && [[engine clipIDsWithoutMedia] isEqual: @[ clip.uniqueID ]],
       "without its colour table a clip is shown as it is, and named");
  NSError *error = nil;
  NSString *xml = [VEMLTEngine exportXMLStringForProject: project
                                                   width: W height: H
                                                     fps: 25.0 error: &error];
  PASS(xml == nil && [error.localizedDescription
                       rangeOfString: @"look.cube"].location != NSNotFound,
       "and the export names the table");
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VETestFixtureDir();
  void (^asItIs)(VEClip *) = ^(VEClip *clip) { };

  check("a missing video", @"/nowhere/beach.mp4", asItIs);
  check("a missing photo with a long name",
        @"/nowhere/a photograph with quite a long name from the holiday.jpg",
        asItIs);
  check("a missing fast video", @"/nowhere/fast.mp4",
        ^(VEClip *clip) { clip.speed = 2.0; clip.sourceIn = 0.0;
                          clip.sourceOut = 4.0; });
  check("a missing video, reversed", @"/nowhere/back.mp4",
        ^(VEClip *clip) { clip.reversed = YES; });
  check("a missing frozen video", @"/nowhere/still.mp4",
        ^(VEClip *clip) { clip.frozen = YES; });

  for (NSString *name in @[ @"broken.mp4", @"broken.jpg", @"broken.wav",
                            @"broken.mov" ])
    {
      NSString *junk =
        [VETestFixtureDir() stringByAppendingPathComponent: name];
      [[@"this is not media" dataUsingEncoding: NSASCIIStringEncoding]
        writeToFile: junk atomically: YES];
      check(name.UTF8String, junk, asItIs);
    }

  checkReturn();
  checkOtherTracks();
  checkEffectFile();

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
