/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The film is cut by its words: with the picture and all other sounds, in one
 * step, where it is quiet. Subtitles and chapters are made of the words.
 * Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AppDelegate+Speech.h"
#import "MainWindowController.h"
#import "MainWindowController+Validation.h"
#import "TimelineController.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEFilmSpeech.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProject+Speech.h"
#import "VESoundLevels.h"
#import "VESpeechStore.h"
#import "VESubtitle.h"
#import "VETestFilm.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VETranscript.h"
#import "VETranscriptController+Edits.h"
#import "VETranscriptView.h"
#import "VideoDocument.h"

static VETestFilm *film;

/* The project as it would be saved. */
static NSDictionary *saved(void)
{
  return [[[film.document.project plistRepresentation] copy] autorelease];
}

static double length(void)
{
  return [film.document.project.timeline totalDuration];
}

static void undo(void)
{
  [film.document.commandStack undo];
  [film.document.timelineController refreshAfterModelChange: nil];
  [VETestFilm run: 0.1];
}

/* What a dialog does while it is open, at the end the answer. */
@interface Answer : NSObject
{
@public
  void (^block)(NSWindow *);
}
@end
@implementation Answer
- (void)give
{
  block([NSApp modalWindow]);
  /* A modal loop that is ended from a timer goes on until the next event. */
  [NSApp postEvent: [NSEvent otherEventWithType: NSApplicationDefined
    location: NSZeroPoint modifierFlags: 0 timestamp: 0 windowNumber: 0
    context: nil subtype: 0 data1: 0 data2: 0] atStart: NO];
}
+ (void)with:(void (^)(NSWindow *))block
{
  Answer *answer = [[Answer new] autorelease];
  answer->block = [[block copy] autorelease];
  [answer retain];
  [answer performSelector: @selector(give) withObject: nil afterDelay: 0.3
                  inModes: @[ NSModalPanelRunLoopMode,
                              NSDefaultRunLoopMode ]];
}
@end

static id viewOfClass(NSView *view, Class kind, NSString *title)
{
  if ([view isKindOfClass: kind]
      && (title == nil || [[(NSButton *)view title] isEqualToString: title]))
    return view;
  for (NSView *sub in [view subviews])
    {
      id found = viewOfClass(sub, kind, title);
      if (found != nil)
        return found;
    }
  return nil;
}

static void press(NSWindow *window, NSString *title)
{
  NSButton *button =
    viewOfClass([window contentView], [NSButton class], title);
  if (button == nil)
    [NSApp abortModal];
  else
    [button performClick: nil];
}

static BOOL onlyPictures(void)
{
  for (VETrack *track in film.document.project.timeline.tracks)
    for (VEClip *clip in track.clips)
      if (fabs(clip.timelineStart * 25.0
               - round(clip.timelineStart * 25.0)) > 1e-4)
        return NO;
  return YES;
}

static void testCutting(void)
{
  VETranscriptView *text = [film text];
  VideoDocument *document = film.document;
  VETimeline *timeline = document.project.timeline;
  NSDictionary *before = saved();
  double whole = length();

  /* 0 Now, 1 we, 2 open, 3 the, 4 wrong, 5 window., 6 pause, 7 We ... */
  [film clickItem: 3 times: 1 shift: NO];
  [film clickItem: 4 times: 1 shift: YES];
  [film pressKey: NSDeleteCharacter];
  PASS([[film read] hasPrefix: @"Now we open window. ["],
       "Delete takes the selected words out (%s)", [[film read] UTF8String]);
  double gone = whole - length();
  PASS(fabs(gone - 0.8) < 0.13, "the film is as much shorter (%.2f s)", gone);
  NSArray<VEClip *> *clips = [timeline trackForKind: VETrackKindMain].clips;
  PASS([clips count] == 2 && fabs(clips[0].timelineEnd
         - clips[1].timelineStart) < 1e-6, "the gap is closed");
  VETrack *music = [timeline trackForKind: VETrackKindMusic];
  PASS([music.clips count] == 2 && fabs(music.clips[0].timelineEnd
         - clips[0].timelineEnd) < 1e-6
       && fabs((music.clips[1].sourceIn - music.clips[0].sourceOut) - gone)
            < 1e-6, "the computer's sound is cut at the same place");
  VESoundLevels *levels = [[VESpeechStore sharedStore]
    levelsOfFile: [film.asset.fileURL path]];
  PASS([levels levelAtTime: clips[0].sourceOut] < -50.0
       && [levels levelAtTime: clips[1].sourceIn] < -50.0,
       "both cuts are where nobody speaks (%.1f and %.1f dB)",
       [levels levelAtTime: clips[0].sourceOut],
       [levels levelAtTime: clips[1].sourceIn]);
  PASS(onlyPictures(), "and between two pictures");
  PASS(fabs(clips[0].fadeOutSeconds - 0.03) < 1e-6
       && fabs(clips[1].fadeInSeconds - 0.03) < 1e-6,
       "a short fade keeps them from clicking");
  PASS(fabs([document.timelineController playheadTime]
            - clips[0].timelineEnd) < 0.041, "the playhead is at the cut");
  undo();
  PASS_EQUAL(saved(), before, "one step takes all of it back");
  PASS([text.transcript.items count] == [[film read]
         componentsSeparatedByString: @" "].count
         - [[[film read] componentsSeparatedByString: @" s]"] count] + 1,
       "and the words are there again");

  /* --- a pause --- */
  [film clickItem: 6 times: 1 shift: NO];
  [film pressKey: NSDeleteCharacter];
  PASS([[film read] hasPrefix: @"Now we open the wrong window. We open"],
       "a pause is cut in the same way");
  undo();

  /* --- all of a sentence, from the menu --- */
  [film clickItem: 0 times: 1 shift: NO];
  [film clickItem: 6 times: 1 shift: YES];
  [(AppDelegate *)[NSApp delegate] cutWords: nil];
  [VETestFilm run: 0.1];
  PASS([[film read] hasPrefix: @"We open the window."],
       "the menu does the same (%s)", [[film read] UTF8String]);
  [document.commandStack undo];
  [document.commandStack redo];
  [document.commandStack undo];
  [document.timelineController refreshAfterModelChange: nil];
  [VETestFilm run: 0.1];
  PASS_EQUAL(saved(), before, "undo and redo work");
}

static void testRetakes(void)
{
  VETranscriptView *text = [film text];
  PASS([text.retakes count] == 1 && [text.retakes[0] count] == 2,
       "a sentence that is said again is marked");
  [film shot: @"retake.png"];
  NSDictionary *before = saved();
  /* The second of them. */
  NSUInteger second = [text.retakes[0][1] rangeValue].location;
  NSString *kept = [text.transcript textOfItems:
                     [text.retakes[0][1] rangeValue]];
  [film clickItem: second times: 1 shift: NO];
  NSMenu *menu = [text menuForEvent: nil];
  PASS([menu indexOfItemWithTarget: nil
                         andAction: @selector(keepOnlyThisTake:)] >= 0,
       "the context menu offers to keep it");
  [(AppDelegate *)[NSApp delegate] keepOnlyThisTake: nil];
  [VETestFilm run: 0.1];
  PASS([text.retakes count] == 0
       && [[film read] rangeOfString: kept].location != NSNotFound,
       "only the chosen one is left (%s)", [[film read] UTF8String]);
  undo();
  PASS_EQUAL(saved(), before, "which one step takes back");
}

static void testPauses(void)
{
  NSDictionary *before = saved();
  double whole = length();
  __block NSString *said = nil;
  [Answer with: ^(NSWindow *window) {
    [film shot: @"pauses.png"];
    for (NSView *view in [[window contentView] subviews])
      if ([view isKindOfClass: [NSTextField class]]
          && [[(NSTextField *)view stringValue] hasPrefix: @"The film gets"])
        said = [[(NSTextField *)view stringValue] retain];
    press(window, @"Shorten");
  }];
  [film.text setSelection: NSMakeRange(0, 0)];
  [(AppDelegate *)[NSApp delegate] shortenPauses: nil];
  [VETestFilm run: 0.1];
  double gone = whole - length();
  PASS(gone > 4.0 && gone < 8.0, "the pauses are shorter (%.2f s)", gone);
  NSString *expected = [NSString stringWithFormat:
    @"The film gets %.1f seconds shorter:", gone];
  PASS([said isEqualToString: expected],
       "by as much as the dialog said (%s)", [said UTF8String]);
  int left = 0;
  for (VETranscriptItem *item in film.text.transcript.items)
    if (item.isPause)
      left += item.duration > 20.0 ? 1 : 100;
  PASS(left == 1, "but not the long one, in which something may be shown");
  PASS([[film.document.project.timeline trackForKind: VETrackKindMain].clips
         count] >= 3 && onlyPictures(), "each was cut on its own");
  undo();
  PASS_EQUAL(saved(), before, "one step takes all of them back");

  /* --- only the selected one --- */
  /* The text follows the undo a moment later, on a busy machine much later. */
  for (int i = 0; i < 100 && ([film.text.transcript.items count] < 7
                       || ![film.text.transcript.items[6] isPause]); i++)
    [VETestFilm run: 0.1];
  [film clickItem: 6 times: 1 shift: NO];
  [Answer with: ^(NSWindow *window) {
    NSTableView *table =
      viewOfClass([window contentView], [NSTableView class], nil);
    PASS([table numberOfRows] == 1, "a selected pause is the only one");
    press(window, @"Cancel");
  }];
  [(AppDelegate *)[NSApp delegate] shortenPauses: nil];
  PASS_EQUAL(saved(), before, "Cancel changes nothing");
}

/* A second voice of which nothing is known, over the middle of the film. */
static void testUnknown(void)
{
  VideoDocument *document = film.document;
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *path = [film.folder stringByAppendingPathComponent: @"Voice.mkv"];
  [files copyItemAtPath: [film.asset.fileURL path] toPath: path error: NULL];
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = @"Voice";
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.mediaType = VEMediaTypeAudio;
  asset.hasAudio = YES;
  asset.durationSeconds = 40.0;
  [document.project addAsset: asset];
  VEClip *voice = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  voice.sourceOut = 10.0;
  voice.timelineStart = 15.0;
  VETrack *track =
    [document.project.timeline trackForKind: VETrackKindOverlay];
  [track addClip: voice];
  [document.speech update];
  [document.timelineController refreshAfterModelChange: nil];
  [VETestFilm run: 0.2];
  NSDictionary *before = saved();
  [VETestFilm wait: ^BOOL {
    for (VETranscriptItem *item in film.text.transcript.items)
      if (item.isUnknown)
        return YES;
    return NO; }];
  NSArray<VETranscriptItem *> *items = film.text.transcript.items;
  NSUInteger where = NSNotFound;
  for (NSUInteger i = 0; i < [items count]; i++)
    if (items[i].isPause && items[i].start < 15.0 && items[i].end > 25.0)
      where = i;
  PASS(where != NSNotFound && items[where].isUnknown,
       "where nobody has listened is no pause");
  [film clickItem: where times: 1 shift: NO];
  [film pressKey: NSDeleteCharacter];
  PASS_EQUAL(saved(), before, "and Delete does not cut it");
  [film.text setSelection: NSMakeRange(0, 0)];

  __block NSInteger rows = 0;
  __block BOOL named = NO;
  NSUInteger asked = [film.service.recognizers count];
  [Answer with: ^(NSWindow *window) {
    [film shot: @"pauses-unknown.png"];
    rows = [viewOfClass([window contentView], [NSTableView class], nil)
             numberOfRows];
    for (NSView *view in [[window contentView] subviews])
      if ([view isKindOfClass: [NSTextField class]]
          && [[(NSTextField *)view stringValue] hasSuffix: @": Voice"])
        named = YES;
    press(window, @"Recognize Speech");
  }];
  [(AppDelegate *)[NSApp delegate] shortenPauses: nil];
  PASS(rows == 3 && named, "Shorten Pauses leaves it out and names the clip");
  PASS_EQUAL(saved(), before, "its button changes nothing");
  PASS([VETestFilm wait: ^BOOL {
         return [film.service.recognizers count] > asked; }]
       && [[film.service last].path isEqualToString: path],
       "but has it recognized");
  [document.speech cancel];
  [track removeClip: voice];
  [document.speech update];
  [document.timelineController refreshAfterModelChange: nil];
  [VETestFilm run: 0.2];
}

static void testSubtitles(void)
{
  VideoDocument *document = film.document;
  NSDictionary *before = saved();
  [(AppDelegate *)[NSApp delegate] subtitlesFromSpeech: nil];
  [VETestFilm run: 0.1];
  NSArray<VESubtitle *> *subtitles = document.project.subtitles;
  PASS([subtitles count] >= 4
       && [subtitles[0].text isEqualToString: @"Now we open the wrong window."]
       && fabs(subtitles[0].startTime - 0.52) < 0.05,
       "the words become subtitles (%lu)", (unsigned long)[subtitles count]);
  [film shot: @"subtitles.png"];

  [Answer with: ^(NSWindow *window) { press(window, @"Cancel"); }];
  NSDictionary *with = saved();
  [(AppDelegate *)[NSApp delegate] subtitlesFromSpeech: nil];
  PASS_EQUAL(saved(), with, "others are not replaced unasked");
  undo();
  PASS_EQUAL(saved(), before, "and one step takes them away");
}

static void testChapters(void)
{
  VideoDocument *document = film.document;
  NSDictionary *before = saved();
  [Answer with: ^(NSWindow *window) {
    [film shot: @"chapters.png"];
    press(window, @"Add Chapters");
  }];
  [(AppDelegate *)[NSApp delegate] chaptersFromPauses: nil];
  [VETestFilm run: 0.1];
  NSArray<VETimelineMarker *> *markers = document.project.timeline.markers;
  PASS([markers count] == 2 && [markers[0] time] == 0.0
       && [[markers[1] label] isEqualToString: @"Here are the settings"],
       "a long pause begins a chapter");
  [Answer with: ^(NSWindow *window) {
    NSTableView *table =
      viewOfClass([window contentView], [NSTableView class], nil);
    PASS([table numberOfRows] == 0, "where a marker is no other is offered");
    press(window, @"Cancel");
  }];
  [(AppDelegate *)[NSApp delegate] chaptersFromPauses: nil];
  undo();
  PASS_EQUAL(saved(), before, "one step takes all chapters away");
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  AppDelegate *delegate = [AppDelegate new];
  [NSApp setDelegate: delegate];
  [[NSDocumentController sharedDocumentController] class];
  film = [[VETestFilm alloc] initWithWords: @[
    @[ @0.52, @"Now we open the wrong window." ],
    @[ @5.21, @"We open the window." ],
    @[ @9.13, @"We open the window. It shows everything." ],
    @[ @36.4, @"Here are the settings." ] ] length: 40.0];
  VideoDocument *document = film.document;
  [[NSDocumentController sharedDocumentController] addDocument: document];
  /* The sound of the computer, recorded at the same time. */
  VEClip *sound = [[VEClip clipWithAssetID: film.asset.uniqueID] autorelease];
  sound.sourceOut = 40.0;
  VETrack *music =
    [document.project.timeline trackForKind: VETrackKindMusic];
  [music addClip: sound];
  [document.timelineController refreshAfterModelChange: nil];

  MainWindowController *window = document.mainWindowController;
  NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"x"
    action: @selector(cutWords:) keyEquivalent: @""] autorelease];
  PASS(![window validateMenuItem: item] && [[item toolTip] length] > 0,
       "nothing can be cut before words are known, and it says why");
  [[film transcript] showTranscript];
  [film recognize];
  PASS([[film read] hasPrefix: @"Now we open the wrong window. [2."]
       && [[film read] rangeOfString: @"Now" options: NSBackwardsSearch]
            .location == 0, "what two clips say at once is read once (%s)",
       [[film read] UTF8String]);
  PASS(![window validateMenuItem: item], "a selection is needed as well");
  [film clickItem: 0 times: 1 shift: NO];
  PASS([window validateMenuItem: item], "then it can be done");

  testCutting();
  testRetakes();
  testPauses();
  testUnknown();
  testSubtitles();
  testChapters();
  [film end];
  [film release];
  [arp release];
  return 0;
}
