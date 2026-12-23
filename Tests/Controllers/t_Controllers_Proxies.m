/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * What the Proxies setting of a project does: Automatic makes proxies and
 * shows them, Never neither, Ask asks once. The film is always shown, with
 * or without its proxies, and nothing is made while it plays.
 *
 * A proxy that shows blue for a red film tells which of the two the
 * viewer shows.
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#include "../VETestShell.h"

#import "NSTask+VELaunch.h"
#import "MediaLibraryController.h"
#import "TimelineController.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEAgentPictures.h"
#import "VEDecodeSpeed.h"
#import "VEExportSettings.h"
#import "VEFilmExport.h"
#import "VEMLTEngine.h"
#import "VEMediaAsset.h"
#import "VEMediaBrowserView.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VEProxyManager.h"
#import "VEProxyPreparation.h"
#import "VERecoveryStore.h"
#import "VESetProjectValueCommand.h"
#import "VEBuildOptions.h"
#if VE_UPLOAD
#import "VEUploadCoordinator.h"
#endif
#import "VETimeline.h"
#import "VEWaveformStore.h"
#import "ViewerController.h"
#import "VideoDocument.h"
#include <unistd.h>

static NSString *Scratch(void)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-proxies-%d", (int)getpid()]];
}

static NSString *Film(NSString *name, NSString *colour, int seconds)
{
  NSString *path = [Scratch() stringByAppendingPathComponent: name];
  NSString *command = [NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -y -f lavfi -i color=c=%@:s=320x240:r=25 "
    @"-t %d -c:v libx264 -preset ultrafast -pix_fmt yuv420p '%@'",
    colour, seconds, path];
  if (VETestShell([command UTF8String]) != 0)
    [NSException raise: NSGenericException format: @"no film %@", name];
  return path;
}

/* A film that is said to be large, so that it is measured or made. */
static VEMediaAsset *Asset(NSString *path, double seconds)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = [path lastPathComponent];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.mediaType = VEMediaTypeVideo;
  asset.durationSeconds = seconds;
  asset.width = 1920;
  asset.height = 1080;
  asset.framesPerSecond = 25.0;
  return asset;
}

static void PlaysBadly(VEMediaAsset *asset, BOOL badly)
{
  VEDecodeSpeed *speed = [[VEDecodeSpeed new] autorelease];
  speed.frames = 24;
  speed.processorSeconds = badly ? 100.0 : 0.001;
  speed.keyframeDistance = 25;
  speed.framesPerSecond = 25.0;
  speed.shorterSide = 1080;
  [[VEProxyManager sharedManager] setSpeed: speed forAsset: asset];
}

static VideoDocument *Document(VEProxyMode mode)
{
  VideoDocument *document = [VideoDocument new];
  document.recoveryStore = [[[VERecoveryStore alloc] initWithDirectory:
    [Scratch() stringByAppendingPathComponent: @"recovery"]] autorelease];
  document.project.settings.proxyMode = mode;
  document.project.settings.width = 320;
  document.project.settings.height = 240;
  return document;
}

static void Add(VideoDocument *document, VEMediaAsset *asset)
{
  [document.project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = asset.durationSeconds;
  [document.project.timeline appendClipsToMain: @[ clip ]];
  [document.timelineController refreshAfterModelChange: nil];
  [document.proxyPreparation update];
}

static void Spin(double seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static BOOL WaitUntil(BOOL (^done)(void), double seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while (!done() && [end timeIntervalSinceNow] > 0.0)
    Spin(0.05);
  return done();
}

/* 'r' or 'b' for what the viewer's engine shows at a moment, 'x' for
 * something else. */
static char CentreOf(NSImage *image)
{
  NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:
    [image TIFFRepresentation]];
  if (rep == nil)
    return '-';
  const unsigned char *pixel = [rep bitmapData]
    + ([rep pixelsHigh] / 2) * [rep bytesPerRow]
    + ([rep pixelsWide] / 2) * [rep samplesPerPixel];
  if (pixel[0] > 150 && pixel[2] < 80)
    return 'r';
  if (pixel[2] > 150 && pixel[0] < 80)
    return 'b';
  return 'x';
}

static char Shown(VideoDocument *document, double time)
{
  return CentreOf([document.engine renderFrameAtTime: time]);
}

static char CentreOfFile(NSString *path)
{
  NSBitmapImageRep *rep = path == nil ? nil
    : [NSBitmapImageRep imageRepWithData:
        [NSData dataWithContentsOfFile: path]];
  if (rep == nil)
    return '-';
  const unsigned char *pixel = [rep bitmapData]
    + ([rep pixelsHigh] / 2) * [rep bytesPerRow]
    + ([rep pixelsWide] / 2) * [rep samplesPerPixel];
  if (pixel[0] > 150 && pixel[2] < 80)
    return 'r';
  if (pixel[2] > 150 && pixel[0] < 80)
    return 'b';
  return 'x';
}

static BOOL UsesProxy(VideoDocument *document)
{
  /* Asking for a picture brings the graph up to date. */
  [document.engine renderFrameAtTime: 0.2];
  return [[(VEMLTEngine *) document.engine mltXMLString]
           rangeOfString: @"/Proxies/"].location != NSNotFound;
}

static void SetMode(VideoDocument *document, VEProxyMode mode)
{
  VESetProjectValueCommand *command = [[[VESetProjectValueCommand alloc]
    initWithProject: document.project keyPath: @"settings.proxyMode"
    value: @(mode) name: @"Proxies"] autorelease];
  [document.commandStack executeCommand: command];
  [document.timelineController refreshAfterModelChange: nil];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSFileManager *files = [NSFileManager defaultManager];
  [files createDirectoryAtPath: Scratch() withIntermediateDirectories: YES
                    attributes: nil error: NULL];
  [VEWaveformStore setCacheBaseDirectory:
    [Scratch() stringByAppendingPathComponent: @"Cache"]];
  VEProxyManager *manager = [VEProxyManager sharedManager];
  NSString *blue = Film(@"blue.mp4", @"blue", 2);

  /* A red film whose proxy is blue. */
  VEMediaAsset *red = Asset(Film(@"red.mp4", @"red", 2), 2.0);
  PlaysBadly(red, YES);
  system([[NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -y -i '%@' -c copy -f mov '%@'", blue,
    [manager placeOfProxyForAsset: red]] UTF8String]);

  /* Never. */
  VideoDocument *never = Document(VEProxyModeNever);
  [never makeWindowControllers];
  NSUInteger before = [NSTask registeredLaunchCount];
  Add(never, red);
  Spin(0.5);
  PASS(Shown(never, 0.5) == 'r' && !UsesProxy(never),
       "Never: a proxy that is there is not shown (%c)", Shown(never, 0.5));
  VEMediaAsset *unmeasured = Asset(Film(@"other.mp4", @"red", 2), 2.0);
  Add(never, unmeasured);
  Spin(1.0);
  PASS([manager stateOfAsset: unmeasured] == VEProxyStateUnknown
       && [NSTask registeredLaunchCount] == before
       && manager.assetInWork == nil,
       "Never: no film is measured and no proxy made");
  PASS([never.proxyPreparation activityText] == nil,
       "Never: the library shows no work");

  /* Automatic, with the proxy there. */
  VideoDocument *automatic = Document(VEProxyModeAutomatic);
  [automatic makeWindowControllers];
  Add(automatic, red);
  PASS(Shown(automatic, 0.5) == 'b' && UsesProxy(automatic),
       "Automatic: the viewer shows the proxy (%c)", Shown(automatic, 0.5));

  /* A still frame and what an assistant looks at come from the film. */
  NSString *still = [Scratch() stringByAppendingPathComponent: @"still.png"];
  VEFilmExport *export = [[[VEFilmExport alloc]
    initWithProject: automatic.project
           settings: [VEExportSettings
                       settingsForPurpose: VEExportPurposePicture
                                  project: automatic.project]
               path: still] autorelease];
  export.pictureTime = 0.5;
  __block BOOL over = NO;
  export.completionHandler = ^(NSError *warning, NSError *error) {
    (void)warning;
    if (error != nil)
      NSLog(@"%@", error);
    over = YES;
  };
  [export start];
  WaitUntil(^BOOL { return over; }, 60.0);
  PASS(CentreOfFile(still) == 'r',
       "a still frame is made from the film itself (%c)",
       CentreOfFile(still));
#if VE_UPLOAD
  NSImage *thumbnail = [VEUploadCoordinator
    thumbnailOfProject: automatic.project atTime: 0.5];
  PASS(CentreOf(thumbnail) == 'r' && [thumbnail size].height == 720.0,
       "and so is the thumbnail for YouTube (%c, %.0f high)",
       CentreOf(thumbnail), [thumbnail size].height);
#endif
  NSError *error = nil;
  NSDictionary *seen = [VEAgentPictures
    pictureOfFilm: [automatic.project plistRepresentation]
           atTime: 0.5 area: NSMakeRect(0.0, 0.0, 1.0, 1.0) width: 320
             task: nil error: &error];
  PASS(CentreOfFile(seen[@"path"]) == 'r',
       "and so is the picture an assistant gets (%c)",
       CentreOfFile(seen[@"path"]));
  PASS(Shown(automatic, 0.5) == 'b', "while the viewer shows the proxy");

  [automatic.timelineController setPlayheadTime: 1.0];
  SetMode(automatic, VEProxyModeNever);
  PASS(Shown(automatic, 0.5) == 'r' && !UsesProxy(automatic),
       "set to Never, it shows the film itself at once (%c)",
       Shown(automatic, 0.5));
  PASS(fabs([automatic.timelineController playheadTime] - 1.0) < 0.001,
       "at the picture it stood on");
  [automatic.commandStack undo];
  [automatic.timelineController refreshAfterModelChange: nil];
  PASS(automatic.project.settings.proxyMode == VEProxyModeAutomatic
       && Shown(automatic, 0.5) == 'b',
       "the setting is undone like any edit, and the proxy is back (%c)",
       Shown(automatic, 0.5));

  /* Automatic, a film that has none yet: the edit does not wait. */
  VEMediaAsset *second = Asset(Film(@"second.mp4", @"red", 12), 12.0);
  PlaysBadly(second, YES);
  Add(automatic, second);
  PASS([manager stateOfAsset: second] == VEProxyStateMaking
       && [manager proxyPathForAsset: second] == nil,
       "Automatic: a film that plays badly gets a proxy made");
  PASS(Shown(automatic, 3.0) == 'r'
       && fabs([automatic.engine duration] - 14.0) < 0.1,
       "the film is in the timeline and shown from its file meanwhile (%c)",
       Shown(automatic, 3.0));
  NSString *activity = [[automatic.mediaLibraryController browserView]
                         activityText];
  PASS([activity rangeOfString: @"second.mp4"].location != NSNotFound,
       "the library says which proxy is made (%s)", [activity UTF8String]);
  PASS(WaitUntil(^BOOL { return [manager proxyPathForAsset: second] != nil; },
                 120.0), "the proxy gets ready");
  Spin(0.3);
  NSString *xml = [(VEMLTEngine *) automatic.engine mltXMLString];
  PASS([xml rangeOfString: [[manager proxyPathForAsset: second]
                             lastPathComponent]].location != NSNotFound
       && Shown(automatic, 3.0) == 'r',
       "and the viewer shows it from then on, without an edit");
  PASS([[automatic.mediaLibraryController browserView] activityText] == nil,
       "the library shows no more work");

  /* Stop. */
  /* Long enough to be in work for seconds on a fast machine too. */
  VEMediaAsset *third = Asset(Film(@"third.mp4", @"red", 600), 600.0);
  PlaysBadly(third, YES);
  Add(automatic, third);
  PASS(WaitUntil(^BOOL { return manager.fractionInWork > 0.0; }, 60.0)
       && [[automatic.mediaLibraryController browserView] activityText]
          != nil, "a third proxy is in work");
  [automatic.mediaLibraryController stopActivity: nil];
  PASS(WaitUntil(^BOOL { return manager.assetInWork == nil; }, 20.0)
       && [manager proxyPathForAsset: third] == nil
       && [[automatic.mediaLibraryController browserView] activityText]
          == nil,
       "Stop in the library gives it up");
  PASS(UsesProxy(automatic) && Shown(automatic, 0.5) == 'b',
       "the proxies that are ready stay in use");
  SetMode(automatic, VEProxyModeNever);
  SetMode(automatic, VEProxyModeAutomatic);
  PASS([manager stateOfAsset: third] == VEProxyStateMaking,
       "setting Proxies to Automatic anew makes it after all");

  /* Nothing is made while a film plays. */
  [[NSDocumentController sharedDocumentController] addDocument: automatic];
  PASS(manager.busyTest != nil && !manager.busyTest() && !manager.isHeld,
       "nothing plays: proxies are made");
  [automatic.timelineController setPlayheadTime: 0.0];
  [automatic.viewerController showTimelineAtTime: 0.0];
  [automatic.viewerController togglePlayPause: nil];
  PASS([automatic.viewerController isPlaying] && manager.busyTest()
       && manager.isHeld,
       "the film plays: the proxy in work is held from that moment");
  /* What it had written before may still arrive, and a program that had
   * only just started is stopped at the next look. */
  Spin(1.2);
  double reached = manager.fractionInWork;
  Spin(1.5);
  PASS(manager.fractionInWork == reached,
       "it does not go on (%.4f, %.4f)", reached, manager.fractionInWork);
  PASS([[[automatic.mediaLibraryController browserView] activityText]
         rangeOfString: @"wait"].location != NSNotFound,
       "and the library says that it waits (%s)",
       [[[automatic.mediaLibraryController browserView] activityText]
         UTF8String]);
  [automatic.viewerController togglePlayPause: nil];
  PASS(![automatic.viewerController isPlaying] && !manager.isHeld,
       "it goes on when the film stops");
  [[NSDocumentController sharedDocumentController]
    removeDocument: automatic];
  [automatic.mediaLibraryController stopActivity: nil];
  WaitUntil(^BOOL { return manager.assetInWork == nil; }, 20.0);

  /* Ask. */
  VideoDocument *asking = Document(VEProxyModeAsk);
  [asking makeWindowControllers];
  __block NSString *question = nil;
  __block BOOL reply = YES;
  asking.proxyPreparation.answer = ^BOOL(NSString *text) {
    question = [text copy];
    return reply;
  };
  VEMediaAsset *well = Asset(Film(@"well.mp4", @"red", 2), 2.0);
  PlaysBadly(well, NO);
  Add(asking, well);
  Spin(0.5);
  PASS(asking.proxyPreparation.questionsAsked == 0,
       "Ask: nothing is asked while every film plays well");
  VEMediaAsset *fourth = Asset(Film(@"fourth.mp4", @"red", 4), 4.0);
  PlaysBadly(fourth, YES);
  Add(asking, fourth);
  PASS(asking.proxyPreparation.questionsAsked == 0,
       "Ask: nor from inside the edit that brings a film that plays badly");
  Spin(0.5);
  PASS(asking.proxyPreparation.questionsAsked == 1 && question != nil
       && [question rangeOfString: @"One video"].location != NSNotFound
       && [question rangeOfString: @"MB"].location != NSNotFound
       && [question rangeOfString: @"minute"].location != NSNotFound,
       "then once, with what the proxy costs in time and room (%s)",
       [question UTF8String]);
  PASS(asking.project.settings.proxyMode == VEProxyModeAutomatic
       && [asking.commandStack canUndo],
       "the answer Make Proxies sets the project to Automatic, as an edit");
  PASS(WaitUntil(^BOOL { return [manager proxyPathForAsset: fourth] != nil; },
                 120.0), "and the proxy is made");
  VEMediaAsset *fifth = Asset(Film(@"fifth.mp4", @"red", 3), 3.0);
  PlaysBadly(fifth, YES);
  Add(asking, fifth);
  Spin(0.5);
  PASS(asking.proxyPreparation.questionsAsked == 1,
       "a film that comes later is not asked about again");
  WaitUntil(^BOOL { return [manager proxyPathForAsset: fifth] != nil; },
            120.0);

  VideoDocument *refusing = Document(VEProxyModeAsk);
  [refusing makeWindowControllers];
  reply = NO;
  refusing.proxyPreparation.answer = ^BOOL(NSString *text) {
    (void)text;
    return reply;
  };
  VEMediaAsset *sixth = Asset(Film(@"sixth.mp4", @"red", 3), 3.0);
  PlaysBadly(sixth, YES);
  VEMediaAsset *seventh = Asset(Film(@"seventh.mp4", @"red", 3), 3.0);
  PlaysBadly(seventh, YES);
  Add(refusing, sixth);
  Add(refusing, seventh);
  Spin(0.5);
  PASS(refusing.proxyPreparation.questionsAsked == 1
       && refusing.project.settings.proxyMode == VEProxyModeNever,
       "Ask: the answer Use Originals sets the project to Never");
  Add(refusing, red);
  Spin(1.0);
  PASS(refusing.proxyPreparation.questionsAsked == 1
       && [manager proxyPathForAsset: sixth] == nil
       && manager.assetInWork == nil && Shown(refusing, 6.5) == 'r',
       "and no proxy is made, shown or asked about again");

  /* A project that goes takes its work along. */
  [never close];
  [automatic close];
  [asking close];
  [refusing close];
  Spin(0.5);
  PASS(manager.assetInWork == nil, "closed projects leave no work behind");

  [manager reset];
  [files removeItemAtPath: Scratch() error: NULL];
  [arp release];
  return 0;
}
