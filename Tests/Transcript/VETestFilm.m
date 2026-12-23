/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETestFilm.h"

#import "MainWindowController.h"
#import "NSTask+VELaunch.h"
#import "TimelineController.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEFilmSpeech.h"
#import "VEMediaAsset.h"
#import "VEPreferences+Speech.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VESpeechQueue.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VEToolLocator.h"
#import "VETrack.h"
#import "VETranscript.h"
#import "VETranscriptController.h"
#import "VETranscriptView.h"
#import "VEWaveformStore.h"
#import "VideoDocument.h"

@implementation VETestFilm
{
  NSArray<NSArray *> *_words;
}

@synthesize folder = _folder;
@synthesize service = _service;
@synthesize document = _document;
@synthesize asset = _asset;

+ (void)run:(double)seconds
{
  [[NSRunLoop currentRunLoop]
    runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

+ (BOOL)wait:(BOOL (^)(void))test
{
  for (int i = 0; i < 800; i++)
    {
      if (test())
        return YES;
      [self run: 0.05];
    }
  return NO;
}

- (void)ffmpeg:(NSArray *)arguments
{
  NSTask *task = [[NSTask new] autorelease];
  [task setLaunchPath: [VEToolLocator pathOfExecutable: @"ffmpeg"]];
  [task setArguments: [@[ @"-v", @"error", @"-y" ]
    arrayByAddingObjectsFromArray: arguments]];
  [task launchRegistered];
  [task waitUntilExit];
}

- (instancetype)initWithWords:(NSArray<NSArray *> *)words length:(double)length
{
  self = [super init];
  if (self == nil)
    return nil;
  _words = [words copy];
  _folder = [[NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-transcript-%d", (int)getpid()]] copy];
  [[NSFileManager defaultManager] createDirectoryAtPath: _folder
    withIntermediateDirectories: YES attributes: nil error: NULL];
  [VEWaveformStore setCacheBaseDirectory:
    [_folder stringByAppendingPathComponent: @"Cache"]];
  [VEFilmSpeech class];
  [[VEPreferences sharedPreferences] resetToDefaults];
  _service = [VETestSpeechService new];
  [VESpeechQueue sharedQueue].service = _service;

  /* A tone for each word, a very quiet noise in between. */
  NSMutableString *loud = [NSMutableString stringWithString: @"0"];
  for (NSArray *line in words)
    for (VESpokenWord *word in
           [VETestSpeechService wordsOf: line[1] at: [line[0] doubleValue]])
      [loud appendFormat: @"+between(t\\,%.3f\\,%.3f)", word.start, word.end];
  NSString *path = [_folder stringByAppendingPathComponent: @"Talk.mkv"];
  [self ffmpeg: @[ @"-f", @"lavfi", @"-i",
    [NSString stringWithFormat: @"color=c=gray:s=320x180:r=25:d=%f", length],
    @"-f", @"lavfi", @"-i",
    [NSString stringWithFormat:
      @"aevalsrc=0.3*sin(2*PI*300*t)*(%@)+0.0008*random(0):d=%f:s=48000", loud,
      length],
    @"-c:v", @"mpeg4", @"-g", @"25", @"-c:a", @"pcm_s16le", path ]];

  _document = [VideoDocument new];
  _document.recoveryStore = [[[VERecoveryStore alloc] initWithDirectory:
    [_folder stringByAppendingPathComponent: @"Recovery"]] autorelease];
  [_document makeWindowControllers];
  _asset = [VEMediaAsset new];
  _asset.name = @"Talk";
  _asset.fileURL = [NSURL fileURLWithPath: path];
  _asset.mediaType = VEMediaTypeVideo;
  _asset.hasAudio = YES;
  _asset.durationSeconds = length;
  _asset.width = 320;
  _asset.height = 180;
  _document.project.settings.fps = 25.0;
  [_document.project addAsset: _asset];
  VEClip *clip = [[VEClip clipWithAssetID: _asset.uniqueID] autorelease];
  clip.sourceIn = 0.0;
  clip.sourceOut = length;
  VETimeline *timeline = _document.project.timeline;
  [[timeline trackForKind: VETrackKindMain] addClip: clip];
  [_document showWindows];
  [_document.timelineController refreshAfterModelChange: nil];
  [VETestFilm run: 0.3];
  return self;
}

- (void)dealloc
{
  [_words release];
  [_folder release];
  [_service release];
  [_document release];
  [_asset release];
  [super dealloc];
}

- (void)end
{
  [_document close];
  [VETestFilm run: 0.1];
  [[VEPreferences sharedPreferences] resetToDefaults];
  [[NSFileManager defaultManager] removeItemAtPath: _folder error: NULL];
}

- (VETranscriptController *)transcript
{
  return _document.mainWindowController.transcriptController;
}

- (VETranscriptView *)text
{
  return [[self transcript] transcriptView];
}

- (NSString *)read
{
  NSMutableArray<NSString *> *read = [NSMutableArray array];
  for (VETranscriptItem *item in [self text].transcript.items)
    [read addObject: item.isPause ? [VETranscriptView textOfPause: item]
                                  : item.text];
  return [read componentsJoinedByString: @" "];
}

- (void)setWords:(NSArray<NSArray *> *)words
{
  [_words autorelease];
  _words = [words copy];
}

- (void)recognize
{
  NSUInteger before = [_service.recognizers count];
  [_document.speech recognizeAssets: @[ _asset ]];
  [VETestFilm wait: ^BOOL {
    return [_service.recognizers count] > before; }];
  VETestRecognizer *recognizer = [_service last];
  for (NSArray *line in _words)
    [recognizer say: line[1] at: [line[0] doubleValue]];
  [recognizer endWithError: nil];
  [VETestFilm run: 0.1];
}

- (void)clickItem:(NSUInteger)index times:(int)count shift:(BOOL)shift
{
  VETranscriptView *text = [self text];
  [text revealItem: index];
  NSRect rect = [text rectOfItem: index];
  NSPoint point = [text convertPoint: NSMakePoint(NSMidX(rect), NSMidY(rect))
                              toView: nil];
  NSWindow *window = [text window];
  NSEvent *(^event)(NSEventType, int) = ^NSEvent *(NSEventType type, int n) {
    return [NSEvent mouseEventWithType: type location: point
      modifierFlags: shift ? NSShiftKeyMask : 0 timestamp: 0
      windowNumber: [window windowNumber] context: nil eventNumber: 0
      clickCount: n pressure: 1.0];
  };
  for (int i = 1; i <= count; i++)
    {
      [text mouseDown: event(NSLeftMouseDown, i)];
      [text mouseUp: event(NSLeftMouseUp, i)];
    }
  [VETestFilm run: 0.05];
}

- (void)pressKey:(unichar)key
{
  NSString *characters = [NSString stringWithCharacters: &key length: 1];
  [[self text] keyDown: [NSEvent keyEventWithType: NSKeyDown
    location: NSZeroPoint modifierFlags: 0 timestamp: 0
    windowNumber: [[[self text] window] windowNumber] context: nil
    characters: characters charactersIgnoringModifiers: characters
    isARepeat: NO keyCode: 0]];
  [VETestFilm run: 0.05];
}

- (void)shot:(NSString *)name
{
  [VETestFilm shotNamed: name];
}

+ (void)shotNamed:(NSString *)name
{
  NSString *folder = [[[NSProcessInfo processInfo] environment]
                       objectForKey: @"VE_SHOTS"];
  if (folder == nil)
    return;
  [VETestFilm run: 0.5];
  NSTask *task = [[NSTask new] autorelease];
  [task setLaunchPath: [VEToolLocator pathOfExecutable: @"import"]];
  [task setArguments: @[ @"-window", @"root",
                         [folder stringByAppendingPathComponent: name] ]];
  [task launchRegistered];
  [task waitUntilExit];
}

@end
