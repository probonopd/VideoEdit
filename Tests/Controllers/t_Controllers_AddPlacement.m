/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* There is one way from the library into the film, whether through the Add
 * button, a double click, Return or a menu: sound goes under the film,
 * pictures to the cut nearest to the playhead, each with the part that was
 * marked for it and for no other. The viewer shows the film afterwards, and
 * says when there is something wrong with it. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "InspectorController.h"
#import "MainWindowController.h"
#import "MediaLibraryController.h"
#import "TimelineController+Adding.h"
#import "ViewerController.h"
#import "VECommandStack.h"
#import "VEEffectCatalog.h"
#import "VEMLTEngine.h"
#import "VEMediaAsset.h"
#import "VEMediaBrowserView.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VERecoveryStore.h"
#import "VETimeline.h"
#import "MainWindowController+Validation.h"
#import "VETimelineView.h"
#import "VETransportBar.h"
#import "VETestFixtures.h"
#import "VETimelinePasteboard.h"
#include <unistd.h>

/* What the views and buttons call. */
@interface MainWindowController (UnderTest)
- (void)replaceMediaOfClipWithID:(NSString *)clipID withFile:(NSURL *)url;
- (void)mediaBrowserDidRequestAddToTimeline:(id)browser;
@end
@interface ViewerController (UnderTest)
- (void)stepForward:(id)sender;
- (void)stepBackward:(id)sender;
- (void)setPosition:(double)position;
@end

static VEMediaAsset *addAsset(VideoDocument *document, NSString *path,
                              VEMediaType type, double seconds)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.name = [path lastPathComponent];
  asset.mediaType = type;
  asset.hasAudio = type == VEMediaTypeAudio;
  asset.durationSeconds = seconds;
  [document.project addAsset: asset];
  return asset;
}

/* The storyline as "name length name length". */
static NSString *storyline(VideoDocument *document)
{
  NSArray *clips = [document.project.timeline.mainTrack.clips
    sortedArrayUsingComparator: ^NSComparisonResult(VEClip *a, VEClip *b) {
      return [@(a.timelineStart) compare: @(b.timelineStart)];
    }];
  NSMutableArray *words = [NSMutableArray array];
  for (VEClip *clip in clips)
    [words addObject: [NSString stringWithFormat: @"%@ %g",
      [[document.project assetWithID: clip.assetID].name
         stringByDeletingPathExtension],
      round([clip timelineDuration] * 100.0) / 100.0]];
  return [words componentsJoinedByString: @", "];
}

static id find(NSView *view, Class kind, NSString *title)
{
  if ([view isKindOfClass: kind]
      && (title == nil || [[(id)view title] isEqualToString: title]))
    return view;
  for (NSView *sub in [view subviews])
    {
      id found = find(sub, kind, title);
      if (found != nil)
        return found;
    }
  return nil;
}

/* The viewer's "position / length". */
static NSTextField *clockField(NSView *view)
{
  if ([view isKindOfClass: [NSTextField class]] && ![view isHidden]
      && [[(NSTextField *)view stringValue] rangeOfString: @" / "].length > 0)
    return (NSTextField *)view;
  for (NSView *sub in [view subviews])
    {
      NSTextField *found = clockField(sub);
      if (found != nil)
        return found;
    }
  return nil;
}

static BOOL shows(NSView *view, NSString *text)
{
  if ([view isKindOfClass: [NSTextField class]] && ![view isHidden]
      && [[(NSTextField *)view stringValue] rangeOfString: text].length > 0)
    return YES;
  for (NSView *sub in [view subviews])
    if (shows(sub, text))
      return YES;
  return NO;
}

static void press(ViewerController *viewer, NSString *title)
{
  NSButton *button = find([viewer view], [NSButton class], title);
  [NSApp sendAction: [button action] to: [button target] from: button];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  NSString *storePath = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-placement-%d", (int)getpid()]];
  VERecoveryStore *store =
    [[VERecoveryStore alloc] initWithDirectory: storePath];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  MainWindowController *window = document.mainWindowController;
  TimelineController *controller = document.timelineController;
  ViewerController *viewer = document.viewerController;
  VEMediaBrowserView *browser = [document.mediaLibraryController browserView];
  VECommandStack *stack = document.commandStack;
  VETimeline *timeline = document.project.timeline;
  document.project.settings.defaultImageDuration = 3.0;

  NSString *red = VETestRampMP4(), *blue = VETestGreyMP4();
  VEMediaAsset *a = addAsset(document, red, VEMediaTypeVideo, 4.0);
  VEMediaAsset *b = addAsset(document, blue, VEMediaTypeVideo, 4.0);
  VEMediaAsset *p = addAsset(document, VETestPNG(), VEMediaTypeImage, 0.0);
  VEMediaAsset *s = addAsset(document, VETestLoudQuietWAV(),
                             VEMediaTypeAudio, 2.0);
  a.name = @"a";
  b.name = @"b";
  p.name = @"p";
  s.name = @"s";
  [document.mediaLibraryController refreshBrowserAssets];

  /* --- a double click or Return in the library --- */
  [browser selectAssets: @[ a, p, s ]];
  [viewer showAsset: a];
  [viewer setPosition: 1.0];
  press(viewer, @"Set In");
  [viewer setPosition: 2.0];
  press(viewer, @"Set Out");
  [window mediaBrowserDidRequestAddToTimeline: browser];
  PASS_EQUAL(storyline(document), @"a 1, p 3",
             "marks count for their own media, a photo is as long as the "
             "project says");
  VEClip *sound = [[timeline trackForKind: VETrackKindMusic].clips lastObject];
  PASS(sound != nil && [sound timelineDuration] == 2.0
       && sound.timelineStart == 0.0, "and music goes under the film, whole");
  PASS(![viewer showsAsset], "the viewer shows the film");
  PASS(fabs([controller playheadTime] - 4.0) < 1e-9,
       "with the playhead behind what was added (%g)",
       [controller playheadTime]);
  [stack undo];
  PASS([[timeline allClips] count] == 0 && ![stack canUndo],
       "one undo takes all of it back");
  [viewer showAsset: b];
  PASS([viewer markedRangeForAsset: b] == nil && [viewer outPoint] >= 3.9,
       "nothing is marked in the next one");
  [viewer showAsset: a];
  PASS(fabs([viewer inPoint] - 1.0) < 1e-9 && fabs([viewer outPoint] - 2.0)
         < 1e-9, "and the marks are still there when it is shown again");
  [viewer setPosition: 1.417];
  press(viewer, @"Set In");
  PASS(fabs([viewer inPoint] * 30.0 - 43.0) < 1e-6,
       "Set In somewhere else moves the mark, onto a frame (%g)",
       [viewer inPoint]);
  press(viewer, @"Set In");
  [viewer setPosition: 2.0];
  press(viewer, @"Set Out");
  PASS([viewer markedRangeForAsset: a] == nil,
       "and pressed again at the same place takes it away");

  /* --- one after the other --- */
  [browser selectAssets: @[ a ]];
  [viewer showAsset: a];
  press(viewer, @"Add");
  [browser selectAssets: @[ b ]];
  [viewer showAsset: b];
  press(viewer, @"Add");
  PASS_EQUAL(storyline(document), @"a 4, b 4", "adding follows what was added");

  /* --- at a cut, at the end, in the middle of a clip --- */
  [browser selectAssets: @[ p ]];
  [controller setPlayheadTime: 5.0];
  [window mediaBrowserDidRequestAddToTimeline: browser];
  PASS_EQUAL(storyline(document), @"a 4, p 3, b 4",
             "with the playhead in the film, the nearest cut takes it");
  PASS(fabs([controller playheadTime] - 7.0) < 1e-9, "and what is next follows");
  [stack undo];
  [controller setPlayheadTime: 0.0];
  [window mediaBrowserDidRequestAddToTimeline: browser];
  PASS_EQUAL(storyline(document), @"a 4, b 4, p 3",
             "a playhead that was never moved into the film means the end");
  [stack undo];
  [controller setPlayheadTime: 1.0];
  [window appendMediaToFilm: nil];
  PASS_EQUAL(storyline(document), @"a 4, b 4, p 3",
             "Append to Film adds at the end wherever the playhead is");
  [stack undo];
  [controller setPlayheadTime: 1.0];
  [window insertMediaAtPlayhead: nil];
  PASS_EQUAL(storyline(document), @"a 1, p 3, a 3, b 4",
             "Insert at Playhead opens the clip under it");
  [stack undo];
  PASS_EQUAL(storyline(document), @"a 4, b 4", "in one step");
  [controller setPlayheadTime: 3.95];
  [window insertMediaAtPlayhead: nil];
  PASS_EQUAL(storyline(document), @"a 4, p 3, b 4",
             "but does not leave a splinter of it");
  [stack undo];
  [controller setPlayheadTime: 0.0];
  [window insertMediaAtPlayhead: nil];
  PASS_EQUAL(storyline(document), @"p 3, a 4, b 4", "or goes to the start");
  [stack undo];
  [(id <VETimelineViewDelegate>)controller
                  timelineView: [controller timelineView]
    requestInsertOfAssetsWithIDs: @[ p.uniqueID, s.uniqueID ]
                        atTime: 4.0
                 onTrackWithID: timeline.mainTrack.uniqueID];
  PASS([storyline(document) isEqual: @"a 4, p 3, b 4"]
       && [[timeline trackForKind: VETrackKindMusic].clips count] == 1,
       "and so does what is dropped on the storyline");
  [stack undo];

  /* --- dropped on the sound: a film gives its sound, over nothing --- */
  a.hasAudio = b.hasAudio = YES;
  NSUInteger tracks = [timeline.tracks count];
  VETrack *music = [timeline trackForKind: VETrackKindMusic];
  void (^drop)(NSArray *, double) = ^(NSArray *assets, double time) {
    [(id <VETimelineViewDelegate>)controller
                    timelineView: [controller timelineView]
      requestInsertOfAssetsWithIDs: [assets valueForKey: @"uniqueID"]
                          atTime: time
                   onTrackWithID: music.uniqueID];
  };
  drop(@[ a, s ], 1.0);
  PASS([music.clips count] == 2 && [timeline.tracks count] == tracks
       && [[music.clips firstObject] timelineStart] == 1.0
       && [[music.clips lastObject] timelineStart] == 5.0,
       "media dropped on a sound track goes there, one after the other");
  drop(@[ b ], 3.0);
  VETrack *second = [timeline.tracks lastObject];
  PASS([music.clips count] == 2 && [timeline.tracks count] == tracks + 1
       && second.mediaType == VETrackMediaTypeAudio
       && [[second.clips firstObject] timelineStart] == 3.0,
       "but on a new one where something is playing");
  drop(@[ s ], 1.0);
  PASS([timeline.tracks count] == tracks + 1 && [second.clips count] == 2,
       "or on another one that is free then");
  [stack undo];
  [stack undo];
  PASS([timeline.tracks count] == tracks, "one undo takes the track back too");
  [stack redo];
  PASS([[timeline trackWithID: second.uniqueID].clips count] == 1,
       "and redo brings the same one");
  [stack undo];
  [stack undo];

  /* --- added, dropped on a picture track and pasted sound as well --- */
  [browser selectAssets: @[ s ]];
  [controller setPlayheadTime: 1.0];
  [window mediaBrowserDidRequestAddToTimeline: browser];
  [controller setPlayheadTime: 2.0];
  [window mediaBrowserDidRequestAddToTimeline: browser];
  PASS([music.clips count] == 1 && [timeline.tracks count] == tracks + 1
       && [[[timeline.tracks lastObject].clips firstObject] timelineStart]
          == 2.0, "sound added where a sound is gets a track of its own");
  [VETimelinePasteboard setPasteboardName: @"ve-test-placement"];
  [controller timelineView].selectedClipIDs =
    @[ [[music.clips firstObject] uniqueID] ];
  [controller timelineViewDidRequestCopySelected: nil];
  [controller timelineViewDidRequestPaste: nil];
  PASS([music.clips count] == 1 && [timeline.tracks count] == tracks + 2,
       "and so does pasted sound");
  [stack undo];
  [stack undo];
  PASS([timeline.tracks count] == tracks, "each in one step");
  VETrack *overlay = [timeline trackForKind: VETrackKindOverlay];
  [(id <VETimelineViewDelegate>)controller
                  timelineView: [controller timelineView]
    requestInsertOfAssetsWithIDs: @[ s.uniqueID, p.uniqueID ]
                        atTime: 2.0
                 onTrackWithID: overlay.uniqueID];
  PASS([overlay.clips count] == 1 && [timeline.tracks count] == tracks + 1,
       "sound dropped on a picture track is no picture");
  [stack undo];
  [stack undo];
  drop(@[ p ], 0.0);
  PASS([music.clips count] == 0 && [timeline.tracks count] == tracks,
       "a photo has no sound to put there");
  PASS_EQUAL(storyline(document), @"a 4, b 4", "the film is as it was");
  [browser selectAssets: @[ s ]];
  [controller setPlayheadTime: 3.0];
  [window appendMediaToFilm: nil];
  [window appendMediaToFilm: nil];
  sound = [[timeline trackForKind: VETrackKindMusic].clips lastObject];
  PASS(fabs(sound.timelineStart - 2.0) < 1e-9,
       "appended music follows the music (%g)", sound.timelineStart);
  [stack undo];
  [stack undo];

  /* --- the viewer goes with the engine --- */
  VETransportBar *seek = find([viewer view], [VETransportBar class], nil);
  [viewer showAsset: a];
  PASS([viewer showsAsset] && [seek maxValue] < 4.5, "the library's clip is shown");
  [controller handleUndo: nil];
  PASS(![viewer showsAsset] && [seek maxValue] < 4.5 , "until the film changes");
  [controller handleRedo: nil];
  [[seek window] displayIfNeeded];
  [seek setNeedsDisplay: NO];
  [viewer showTimelineAtTime: 6.0];
  PASS([seek doubleValue] == 6.0 && [seek needsDisplay],
       "the knob of the seek bar follows the playhead");

  /* --- other media in the place of a clip --- */
  VEMediaAsset *shorter = [[VEMediaAsset new] autorelease];
  shorter.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  shorter.name = @"short";
  shorter.mediaType = VEMediaTypeVideo;
  shorter.durationSeconds = 1.5;
  NSUInteger known = [document.project.assets count];
  VEClip *first = timeline.mainTrack.clips[0];
  NSString *firstID = first.uniqueID;
  [controller replaceMediaOfClipWithID: firstID withAsset: shorter];
  PASS_EQUAL(storyline(document), @"short 1.5, b 4",
             "a clip is not longer than its new media");
  [stack undo];
  PASS([storyline(document) isEqual: @"a 4, b 4"]
       && [document.project.assets count] == known,
       "one undo brings the old media back");
  [window replaceMediaOfClipWithID: firstID withFile: b.fileURL];
  PASS([[timeline clipWithID: firstID].assetID isEqual: b.uniqueID]
       && [document.project.assets count] == known,
       "a file that is in the library is not added a second time");
  [stack undo];
  VEMediaAsset *other = [[VEMediaAsset new] autorelease];
  other.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  other.name = @"other";
  other.mediaType = VEMediaTypeVideo;
  other.durationSeconds = 5.0;
  [timeline clipWithID: firstID].sourceIn = 2.0;
  [timeline packMainTrack];
  other.durationSeconds = 3.0;
  [controller replaceMediaOfClipWithID: firstID withAsset: other];
  VEClip *replaced = [timeline clipWithID: firstID];
  PASS(replaced.sourceIn == 1.0 && replaced.sourceOut == 3.0,
       "an earlier part is used before a shorter one (%g to %g)",
       replaced.sourceIn, replaced.sourceOut);

  /* --- what is wrong --- */
  NSView *stage = [[viewer valueForKey: @"frameView"] superview];
  CGFloat height = NSHeight([stage frame]);
  /* A plugin for a filter that this system does not have. */
  NSString *folder =
    [VETestFixtureDir() stringByAppendingPathComponent: @"effects"];
  [[NSFileManager defaultManager] createDirectoryAtPath: folder
    withIntermediateDirectories: YES attributes: nil error: NULL];
  NSDictionary *plugin = @{ @"id": @"test.missing", @"label": @"Missing",
    @"category": @"Color", @"service": @"no.such.filter",
    @"parameters": @[] };
  [plugin writeToFile: [folder stringByAppendingPathComponent: @"m.veeffect"]
           atomically: YES];
  [VEEffectCatalog addPluginsFromDirectory: folder];
  VEEffect *effect = [VEEffectCatalog freshEffectWithID: @"test.missing"];
  [[timeline clipWithID: firstID].effects addObject: effect];
  [controller refreshAfterModelChange: nil];
  VEMLTEngine *engine = (VEMLTEngine *)document.engine;
  NSError *problem = engine.graphError;
  PASS(problem != nil && shows([viewer view], [problem localizedDescription]),
       "what is wrong with the film is said over the picture (%s)",
       [[problem localizedDescription] UTF8String]);
  PASS(NSHeight([stage frame]) < height, "where it covers nothing");
  [[timeline clipWithID: firstID].effects removeAllObjects];
  [controller refreshAfterModelChange: nil];
  PASS(engine.graphError == nil
       && NSHeight([stage frame]) == height,
       "and is gone as soon as the film is well again");

  /* --- one frame at a time, 25 to a second --- */
  document.project.settings.fps = 25.0;
  [controller refreshAfterModelChange: nil];
  [viewer showTimelineAtTime: 1.0];
  [viewer stepForward: nil];
  PASS(fabs([viewer position] - 1.04) < 1e-9, "a step is a frame of the film "
       "(%g)", [viewer position]);
  [viewer stepBackward: nil];
  PASS(fabs([viewer position] - 1.0) < 1e-9, "in both directions");
  PASS(shows([viewer view], @"00:00:01:00 / 00:00:06:00"),
       "and the timecode counts them");

  /* --- a file that is gone --- */
  VETimelineView *film = [controller timelineView];
  PASS([film.missingFiles count] == 0
       && [window reasonAgainstAction: @selector(locateMissingMedia:) tag: 0]
          != nil, "nothing is missing and there is nothing to locate");
  NSString *moved = [folder stringByAppendingPathComponent: @"moved.mp4"];
  [[NSFileManager defaultManager] copyItemAtPath: blue toPath: moved
                                           error: NULL];
  b.fileURL = [NSURL fileURLWithPath: moved];
  [[NSFileManager defaultManager] removeItemAtPath: moved error: NULL];
  [controller refreshAfterModelChange: nil];
  VEClip *lost = [timeline.mainTrack.clips lastObject];
  PASS_EQUAL(film.missingFiles, @{ lost.uniqueID: moved },
             "the timeline marks the clip whose file is gone");
  PASS([window reasonAgainstAction: @selector(locateMissingMedia:) tag: 0]
       == nil, "and the menu helps to find it");
  b.fileURL = [NSURL fileURLWithPath: blue];
  [document showRelinkedMedia];
  PASS([film.missingFiles count] == 0, "once found it is marked no more");

  /* --- a deleted clip leaves the inspector --- */
  InspectorController *inspector = document.inspectorController;
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: 0.1]];
  film.selectedClipIDs = [timeline.mainTrack.clips valueForKey: @"uniqueID"];
  [controller timelineViewDidChangeSelection: film];
  PASS([[inspector shownClips] count] == 2, "the inspector shows the selected clips");
  [controller timelineViewDidRequestDeleteSelected: film];
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: 0.1]];
  PASS([[inspector shownClips] count] == 0, "and no longer when they are deleted");
  [controller handleUndo: nil];

  /* --- a film that gets shorter takes the playhead along --- */
  double length = [timeline totalDuration];
  film.selectedClipIDs =
    @[ [[timeline.mainTrack.clips lastObject] uniqueID] ];
  [controller timelineViewDidRequestDuplicateSelected: film];
  double extended = [timeline totalDuration];
  PASS(extended > length + 0.5, "the film gets longer (%g, %g)", length, extended);
  [viewer showTimelineAtTime: extended - 0.2];
  [controller setPlayheadTime: extended - 0.2];
  [controller handleUndo: nil];
  double end = [timeline totalDuration];
  NSArray *clock = [[clockField([viewer view])
    stringValue] componentsSeparatedByString: @" / "];
  PASS(fabs([controller playheadTime] - end) < 1e-6
       && fabs([viewer position] - end) < 0.5 / 25.0
       && [clock count] == 2 && [clock[0] isEqualToString: clock[1]],
       "after the undo playhead, viewer and timecode are at its end "
       "(%g, %g, %g, %s)", end, [controller playheadTime],
       [viewer position],
       [[clock componentsJoinedByString: @" of "] UTF8String]);

  [document close];
  [document release];
  VETestCleanupFixtures();
  [[NSFileManager defaultManager] removeItemAtPath: storePath error: NULL];
  [arp release];
  return 0;
}
