/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Everything in the film that makes a sound is heard at the same time:
 * the film's own sound, two tracks of music and an overlay each carry a
 * tone of their own, which is looked for in the preview and in an
 * exported file.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "Testing.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "../../Model/VETransitionModel.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

enum { FILM = 440, MUSIC = 220, SECOND = 990, OVERLAY = 1540, TONES = 4 };
static const int kTones[TONES] = { FILM, MUSIC, SECOND, OVERLAY };

/* The level of a tone of amplitude 0.2, and of the film's own. */
static const double kLevel = 0.1414, kFilmLevel = 0.125;

static VEClip *clipOf(VEProject *project, NSString *path, double seconds)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.durationSeconds = 4.0;
  asset.hasAudio = YES;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = 0.0;
  clip.sourceOut = seconds;
  return clip;
}

/* A grey picture with a tone. */
static NSString *overlayFile(void)
{
  NSString *path = [VETestFixtureDir()
    stringByAppendingPathComponent: @"overlay-tone.mov"];
  if (![[NSFileManager defaultManager] fileExistsAtPath: path]
      && !VETestRunShell([NSString stringWithFormat:
           @"ffmpeg -nostdin -loglevel error -i \"%@\" -i \"%@\" -map 0:v "
           @"-map 1:a -c copy \"%@\"", VETestGreyMP4(),
           VETestSineWAV(OVERLAY, 0.2), path]))
    exit(2);
  return path;
}

static VEProject *newFilm(void)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 320;
  project.settings.height = 180;
  [project.timeline appendClipsToMain:
    @[ clipOf(project, VETestCornersMP4(), 4.0) ]];
  return project;
}

static VETrack *mainTrack(VEProject *project)
{
  return [project.timeline trackForKind: VETrackKindMain];
}

/* The film with music on two tracks and an overlay. */
static VEProject *fullFilm(VETrack **music, VETrack **second,
                           VETrack **overlay)
{
  VEProject *project = newFilm();
  VETimeline *timeline = project.timeline;
  *music = [timeline trackForKind: VETrackKindMusic];
  *second = [timeline addTrackOfKind: VETrackKindMusic
                           mediaType: VETrackMediaTypeAudio];
  *overlay = [timeline trackForKind: VETrackKindOverlay];
  [*music addClip: clipOf(project, VETestSineWAV(MUSIC, 0.2), 4.0)];
  [*second addClip: clipOf(project, VETestSineWAV(SECOND, 0.2), 4.0)];
  [*overlay addClip: clipOf(project, overlayFile(), 4.0)];
  return project;
}

/* Compares the levels of the four tones between 1 and 3 seconds. */
static void expectSound(const char *what, VETestSound all,
                        const double *expected)
{
  VETestSound part = VETestPartOfSound(all, 1.0, 2.0);
  BOOL right = part.count > 0;
  NSMutableString *said = [NSMutableString string];
  for (int i = 0; i < TONES; i++)
    {
      double level = VETestLevelOfFrequency(part, kTones[i]);
      right = right && fabs(level - expected[i]) < 0.006;
      [said appendFormat: @" %d Hz %.3f/%.3f", kTones[i], level, expected[i]];
    }
  PASS(right, "%s:%s", what, said.UTF8String);
  VETestFreeSound(part);
}

static void expectPreview(const char *what, VEProject *project, int channel,
                          const double *expected)
{
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  NSError *error = nil;
  if (![engine synchronizeWithProject: project error: &error])
    fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
  VETestSound sound = VETestEngineSound(engine, 0.0, 4.0, channel);
  expectSound(what, sound, expected);
  VETestFreeSound(sound);
}

static void expectExport(const char *what, VEProject *project,
                         NSString *name, const double *expected)
{
  NSError *error = nil;
  NSString *path = VETestExport(project, name, @{}, &error);
  PASS(path != nil, "%s: exported (%s)", what,
       error ? error.localizedDescription.UTF8String : "-");
  VETestSound sound = VETestFileSound(path);
  expectSound(what, sound, expected);
  VETestFreeSound(sound);
}

static void checkTracks(void)
{
  VETrack *music, *second, *overlay;
  VEProject *project = fullFilm(&music, &second, &overlay);
  const double all[] = { kFilmLevel, kLevel, kLevel, kLevel };
  expectPreview("four sounds at once", project, 0, all);
  expectPreview("four sounds at once, on the right", project, 1, all);
  expectExport("four sounds at once, in the file", project, @"all.mp4", all);

  music.muted = YES;
  const double withoutMusic[] = { kFilmLevel, 0.0, kLevel, kLevel };
  expectPreview("the music muted", project, 0, withoutMusic);
  music.muted = NO;

  second.soloed = YES;
  const double onlySecond[] = { 0.0, 0.0, kLevel, 0.0 };
  expectPreview("the second music track alone", project, 0, onlySecond);
  overlay.soloed = YES;
  const double two[] = { 0.0, 0.0, kLevel, kLevel };
  expectPreview("two tracks alone", project, 0, two);
  expectExport("two tracks alone, in the file", project, @"solo.mp4", two);
  second.soloed = overlay.soloed = NO;

  /* Titles make no sound; older projects can have them set to solo. */
  VETrack *titles = [project.timeline trackForKind: VETrackKindTitles];
  VEClip *title = [[VEClip titleClipWithText: @"Hello"
                             durationSeconds: 1.0] autorelease];
  [titles addClip: title];
  titles.soloed = YES;
  expectPreview("a title track alone", project, 0, all);
  titles.soloed = NO;
  titles.muted = YES;
  expectPreview("a title track muted", project, 0, all);
  [titles removeClip: title];
  titles.muted = NO;

  mainTrack(project).muted = YES;
  const double withoutFilm[] = { 0.0, kLevel, kLevel, kLevel };
  expectPreview("the film muted", project, 0, withoutFilm);
  mainTrack(project).muted = NO;

  music.gain = 0.5;
  mainTrack(project).gain = 0.8;
  overlay.pan = -1.0;
  const double left[] = { 0.8 * kFilmLevel, 0.5 * kLevel, kLevel, kLevel };
  const double right[] = { 0.8 * kFilmLevel, 0.5 * kLevel, kLevel, 0.0 };
  expectPreview("each track with its own level", project, 0, left);
  expectPreview("and its own place between the speakers", project, 1, right);
  expectExport("both, in the file", project, @"gains.mp4", left);
}

/* Muting is about sound: the pictures stay. */
static void checkPictures(void)
{
  VETrack *music, *second, *overlay;
  VEProject *project = fullFilm(&music, &second, &overlay);
  VEClip *small = [overlay.clips firstObject];
  [small.scaleKeyframes setValue: 0.4 atTime: 0.0];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  NSData *whole = VETestEnginePicture(engine, 1.0, 320, 180);

  mainTrack(project).muted = YES;
  overlay.muted = YES;
  [engine projectDidChange];
  double difference =
    VETestPictureDifference(whole, VETestEnginePicture(engine, 1.0, 320, 180));
  PASS(difference < 0.1, "muted video tracks still show their pictures (%.2f)",
       difference);

  mainTrack(project).muted = NO;
  overlay.muted = NO;
  music.soloed = YES;
  [engine projectDidChange];
  difference =
    VETestPictureDifference(whole, VETestEnginePicture(engine, 1.0, 320, 180));
  PASS(difference < 0.1, "and so they do while the music plays alone (%.2f)",
       difference);
}

/* Two clips of one track at the same time, the second beginning later. */
static void checkOverlap(void)
{
  VEProject *project = newFilm();
  VETrack *music = [project.timeline trackForKind: VETrackKindMusic];
  [music addClip: clipOf(project, VETestSineWAV(MUSIC, 0.2), 4.0)];
  VEClip *speech = clipOf(project, VETestSineWAV(SECOND, 0.2), 2.4);
  speech.timelineStart = 0.8;
  [music addClip: speech];
  const double both[] = { kFilmLevel, kLevel, kLevel, 0.0 };
  expectPreview("two clips of one track", project, 0, both);
  expectExport("two clips of one track, in the file", project,
               @"overlap.mp4", both);
}

/* A transition between two clips leaves the music alone. */
static void checkTransition(void)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 320;
  project.settings.height = 180;
  VEClip *a = clipOf(project, VETestCornersMP4(), 3.0);
  VEClip *b = clipOf(project, overlayFile(), 3.0);
  a.transitionOut = [[VETransitionModel
    transitionWithID: VETransitionDissolve durationSeconds: 2.0]
      autorelease];
  [project.timeline appendClipsToMain: @[ a, b ]];
  [[project.timeline trackForKind: VETrackKindMusic]
    addClip: clipOf(project, VETestSineWAV(MUSIC, 0.2), 4.0)];
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  VETestSound sound = VETestEngineSound(engine, 0.0, 4.0, 0);
  double least = 1.0, most = 0.0;
  for (int i = 0; i < 20; i++)
    {
      VETestSound part = VETestPartOfSound(sound, i * 0.2, 0.2);
      double level = VETestLevelOfFrequency(part, MUSIC);
      least = MIN(least, level);
      most = MAX(most, level);
      VETestFreeSound(part);
    }
  VETestSound start = VETestPartOfSound(sound, 0.2, 0.6);
  VETestSound middle = VETestPartOfSound(sound, 2.05, 0.4);
  VETestSound end = VETestPartOfSound(sound, 3.2, 0.6);
  PASS(least > kLevel - 0.006 && most < kLevel + 0.006,
       "the music does not change while two clips dissolve (%.3f to %.3f)",
       least, most);
  PASS(fabs(VETestLevelOfFrequency(start, FILM) - kFilmLevel) < 0.006
       && fabs(VETestLevelOfFrequency(middle, FILM) - kFilmLevel / 2) < 0.02
       && fabs(VETestLevelOfFrequency(middle, OVERLAY) - kLevel / 2) < 0.02
       && fabs(VETestLevelOfFrequency(end, OVERLAY) - kLevel) < 0.006,
       "and their own sounds go over into each other");
  VETestFreeSound(start);
  VETestFreeSound(middle);
  VETestFreeSound(end);
  VETestFreeSound(sound);
}

/* Several loud sounds together are more than a file can hold. They are
 * turned down together where that happens instead of being cut off, which
 * is heard as a rattle: a tone that is in none of them. */
static void checkLoud(void)
{
  VEProject *project = newFilm();
  mainTrack(project).muted = YES;
  VETimeline *timeline = project.timeline;
  VETrack *second = [timeline addTrackOfKind: VETrackKindMusic
                                   mediaType: VETrackMediaTypeAudio];
  [[timeline trackForKind: VETrackKindMusic]
    addClip: clipOf(project, VETestSineWAV(MUSIC, 0.9), 4.0)];
  [second addClip: clipOf(project, VETestSineWAV(SECOND, 0.9), 4.0)];

  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine synchronizeWithProject: project error: NULL];
  VETestSound sound = VETestEngineSound(engine, 0.0, 4.0, 0);
  VETestSound part = VETestPartOfSound(sound, 1.0, 2.0);
  double peak = 0.0;
  for (NSInteger i = 0; i < sound.count; i++)
    peak = MAX(peak, fabs(sound.samples[i]));
  PASS(sound.count > 0 && peak <= 1.0001,
       "two loud sounds stay within what a file holds (%.3f)", peak);
  double a = VETestLevelOfFrequency(part, MUSIC);
  double b = VETestLevelOfFrequency(part, SECOND);
  PASS(a > 0.25 && fabs(a - b) < 0.03,
       "they keep their balance (%.3f and %.3f)", a, b);
  double foreign = 0.0;
  const int others[] = { 3 * MUSIC, 2 * MUSIC + SECOND, 2 * SECOND - MUSIC,
                         2 * SECOND + MUSIC, 3 * SECOND };
  for (int i = 0; i < 5; i++)
    foreign = MAX(foreign, VETestLevelOfFrequency(part, others[i]));
  PASS(foreign < 0.03 * a, "and nothing is cut off (%.4f)", foreign);
  VETestFreeSound(part);
  VETestFreeSound(sound);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VETestFixtureDir();

  checkTracks();
  checkPictures();
  checkOverlap();
  checkTransition();
  checkLoud();

  VETestCleanupFixtures();
  [arp release];
  return 0;
}
