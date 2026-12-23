/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What VideoEdit suggests for a screen recording: zooms to clicks and
 * waiting taken out, through their dialogs and with undo; and the zoom and
 * the mosaic that are drawn by hand. */

#import <AppKit/AppKit.h>
#include <math.h>
#include <stdlib.h>
#include <unistd.h>
#import "Testing.h"
#import "TimelineController+Recording.h"
#import "TimelineController+Suggestions.h"
#import "VEClip.h"
#import "VEClip+Zoom.h"
#import "VECommandStack.h"
#import "VEEffect.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProject+Clips.h"
#import "VEProjectSettings.h"
#import "VERecoveryStore.h"
#import "VETimeline.h"
#import "VETimelineLayout.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VideoDocument.h"

/* Waits for the button of a dialog to be ready, looks at its list and
 * presses it. */
@interface Presser : NSObject
{
@public
  NSString *text;
  NSInteger rows;
  NSInteger leaveOut;
}
@end

@implementation Presser

static id Find(NSView *view, Class kind, BOOL (^fits)(id view))
{
  if ([view isKindOfClass: kind] && (fits == nil || fits(view)))
    return view;
  for (NSView *part in [view subviews])
    {
      id found = Find(part, kind, fits);
      if (found != nil)
        return found;
    }
  return nil;
}

- (void)press:(NSTimer *)timer
{
  NSView *content = [[NSApp modalWindow] contentView];
  NSButton *confirm = Find(content, [NSButton class], ^BOOL(id button) {
    return [[button keyEquivalent] isEqualToString: @"\r"]; });
  if (confirm == nil || ![confirm isEnabled])
    return;
  [timer invalidate];
  NSTableView *table = Find(content, [NSTableView class], nil);
  rows = [table numberOfRows];
  NSTextField *label = Find(content, [NSTextField class], nil);
  text = [[label stringValue] copy];
  [table selectRowIndexes: [NSIndexSet indexSetWithIndex: 0]
     byExtendingSelection: NO];
  if (leaveOut >= 0)
    [[table dataSource] tableView: table setObjectValue: @NO
                   forTableColumn: [table tableColumns][0] row: leaveOut];
  [confirm performClick: nil];
}

@end

static Presser *Press(NSInteger leaveOut)
{
  Presser *presser = [[Presser new] autorelease];
  presser->leaveOut = leaveOut;
  [[NSRunLoop currentRunLoop] addTimer:
    [NSTimer timerWithTimeInterval: 0.1 target: presser
      selector: @selector(press:) userInfo: nil repeats: YES]
    forMode: NSModalPanelRunLoopMode];
  return presser;
}

static VEMediaAsset *Asset(VideoDocument *document, NSString *path,
                           VEMediaType type)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = [path lastPathComponent];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.mediaType = type;
  asset.durationSeconds = 20.0;
  if (type == VEMediaTypeVideo)
    {
      asset.width = 640;
      asset.height = 400;
    }
  [document.project addAsset: asset];
  return asset;
}

static NSString *Lengths(VETrack *track)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (VEClip *clip in track.clips)
    [parts addObject: [NSString stringWithFormat: @"%.1f",
                                clip.timelineDuration]];
  return [parts componentsJoinedByString: @" "];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-suggest-%d", (int)getpid()]];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath: folder withIntermediateDirectories: YES
                 attributes: nil error: NULL];

  VideoDocument *document = [VideoDocument new];
  document.recoveryStore = [[[VERecoveryStore alloc] initWithDirectory:
    [folder stringByAppendingPathComponent: @"recovery"]] autorelease];
  [document makeWindowControllers];
  [document showWindows];
  document.project.settings.width = 640;
  document.project.settings.height = 400;

  /* Twenty seconds in which only a window opens at 10 s, with clicks at
   * 9.5 s in one corner and at 16 s in another. */
  NSString *moment = @"2026-01-31 12-34-56";
  NSString *(^path)(NSString *) = ^(NSString *format) {
    return [folder stringByAppendingPathComponent:
             [NSString stringWithFormat: format, moment]];
  };
  NSString *picture = path(@"Screen Recording %@.mkv");
  NSString *sound = path(@"Computer Sound %@.mka");
  system([[NSString stringWithFormat: @"ffmpeg -v error -y -f lavfi -i "
    @"color=white:s=640x400:r=30:d=20 -f lavfi -i anullsrc=r=48000:d=20 "
    @"-map 0 -vf \"drawbox=x=300:y=50:w=200:h=200:c=gray:t=fill:"
    @"enable='gte(t,10)'\" -c:v libx264 -preset ultrafast '%@' "
    @"-map 1 -t 20 -c:a flac '%@'", picture, sound] UTF8String]);
  [@"VideoEdit-Events 1 640 400\n9.5 click 0 1 40 40\n"
    @"16.0 click 0 1 600 380\n"
    writeToFile: path(@"Screen Recording %@.events") atomically: YES
       encoding: NSUTF8StringEncoding error: NULL];

  VETimeline *timeline = document.project.timeline;
  TimelineController *controller = document.timelineController;
  VEClip *clip = [[VEClip clipWithAssetID:
    Asset(document, picture, VEMediaTypeVideo).uniqueID] autorelease];
  clip.sourceOut = 20.0;
  [timeline appendClipsToMain: @[ clip ]];
  VEClip *heard = [[VEClip clipWithAssetID:
    Asset(document, sound, VEMediaTypeAudio).uniqueID] autorelease];
  heard.sourceOut = 20.0;
  VETrack *sounds = [timeline trackForKind: VETrackKindMusic];
  [sounds addClip: heard];
  /* Music that was not recorded with it. */
  VEClip *music = [[VEClip clipWithAssetID: Asset(document,
    [folder stringByAppendingPathComponent: @"Music.wav"],
    VEMediaTypeAudio).uniqueID] autorelease];
  music.sourceOut = 20.0;
  [[timeline addTrackOfKind: VETrackKindMusic
                  mediaType: VETrackMediaTypeAudio] addClip: music];
  [controller refreshAfterModelChange: nil];

  PASS([[controller recordingsMeant] isEqualToArray: @[ clip ]]
       && [[document.project soundsRecordedWithClip: clip] count] == 1
       && [[document.project soundsRecordedWithClip: clip] firstObject] == heard,
       "a recording and the sound that belongs to it are known");

  Presser *presser = Press(1);
  [controller suggestZoomsToClicks];
  PASS(presser->rows == 2, "each place that was clicked is suggested (%d)",
       (int)presser->rows);
  PASS([clip hasZoomAtTime: 10.0] && ![clip hasZoomAtTime: 16.2],
       "a zoom that is not wanted is left out");
  PASS([controller playheadTime] > 8.5 && [controller playheadTime] < 10.0,
       "and the first of the others is shown (%g)", [controller playheadTime]);
  [controller setPlayheadTime: 10.0];
  PASS([controller canRemoveZoom], "it can be removed");
  [controller removeZoom];
  PASS(![clip hasZoomAtTime: 10.0], "again");
  [document.commandStack undo];
  PASS([clip hasZoomAtTime: 10.0], "with undo");
  [document.commandStack undo];
  PASS(![clip hasZoomAtTime: 10.0], "of each");

  presser = Press(-1);
  [controller suggestShorterWaiting];
  PASS(presser->rows == 3, "the waiting is found (%d, %s)",
       (int)presser->rows, [presser->text UTF8String]);
  PASS_EQUAL(Lengths(timeline.mainTrack), @"0.5 2.0 1.5 1.2",
             "and cut out of the picture");
  PASS_EQUAL(Lengths(sounds), @"0.5 2.0 1.5 1.2",
             "and of the sound that was recorded with it");
  PASS(fabs(music.timelineDuration - 20.0) < 1e-6, "but not of other music");
  [document.commandStack undo];
  PASS_EQUAL(Lengths(timeline.mainTrack), @"20.0", "in one undo step");

  /* The voice belongs to the recording at any speed. */
  clip.speed = heard.speed = 2.0;
  clip.timelineStart = heard.timelineStart = 0.0;
  [controller shortenWaiting: @[ @[ clip, @4.0, @8.0 ] ] speed: 8.0];
  PASS_EQUAL(Lengths(timeline.mainTrack), @"2.0 0.2 6.0",
             "waiting in a faster recording passes more quickly still");
  PASS_EQUAL(Lengths(sounds), @"2.0 6.0", "and its sound falls silent there");
  [document.commandStack undo];
  clip.speed = heard.speed = 1.0;
  clip.timelineStart = heard.timelineStart = 0.0;

  /* By hand. */
  [controller setPlayheadTime: 2.0];
  [controller zoomToArea: NSMakeRect(0.5, 0.5, 0.25, 0.25)];
  PASS([clip hasZoomAtTime: 3.0]
       && fabs([controller playheadTime] - 2.5) < 0.05,
       "an area that is drawn fills the frame, which is shown");
  [controller hideArea: NSMakeRect(0.0, 0.0, 0.5, 0.5) fromPlayhead: NO];
  VEEffect *mosaic = [clip.effects lastObject];
  PASS_EQUAL(mosaic.effectID, @"mosaic", "a part of it can be hidden");
  PASS(fabs([mosaic valueForParameterNamed: @"center-x"] - 0.5625) < 0.01
       && fabs([mosaic valueForParameterNamed: @"width"] - 0.125) < 0.01,
       "at its place in the picture that is not enlarged (%g, %g)",
       [mosaic valueForParameterNamed: @"center-x"],
       [mosaic valueForParameterNamed: @"width"]);
  [document.commandStack undo];
  PASS([clip.effects count] == 0, "with undo");

  /* From the playhead on. */
  [controller setPlayheadTime: 12.0];
  [controller hideArea: NSMakeRect(0.0, 0.0, 0.5, 0.5) fromPlayhead: YES];
  PASS_EQUAL(Lengths(timeline.mainTrack), @"12.0 8.0",
             "a part of the time is a clip of its own");
  PASS([[timeline.mainTrack.clips[0] effects] count] == 0
       && [[timeline.mainTrack.clips[1] effects] count] == 1,
       "and only that hides the area");
  [document.commandStack undo];
  PASS_EQUAL(Lengths(timeline.mainTrack), @"20.0", "in one undo step");
  while ([document.commandStack canUndo])
    [document.commandStack undo];

  /* A recording that waiting was cut out of is still one recording. */
  presser = Press(-1);
  [controller suggestShorterWaiting];
  NSUInteger pieces = [timeline.mainTrack.clips count];
  PASS(pieces == 4 && [[controller recordingsMeant] count] == pieces,
       "all pieces are selected after waiting was cut out");
  presser = Press(-1);
  [controller suggestZoomsToClicks];
  int zoomed = 0;
  for (VEClip *piece in timeline.mainTrack.clips)
    zoomed += [piece.scaleKeyframes count] > 0;
  PASS(presser->rows == 2 && zoomed == 2,
       "clicks are found in all of them (%d, %d)", (int)presser->rows, zoomed);
  [document.commandStack undo];
  zoomed = 0;
  for (VEClip *piece in timeline.mainTrack.clips)
    zoomed += [piece.scaleKeyframes count] > 0;
  PASS(zoomed == 0, "and one undo takes all zooms out");
  [controller timelineView].selectedClipIDs =
    [timeline.mainTrack.clips valueForKey: @"uniqueID"];
  [controller hideArea: NSMakeRect(0.0, 0.0, 0.5, 0.5) fromPlayhead: NO];
  NSUInteger hidden = 0;
  for (VEClip *piece in timeline.mainTrack.clips)
    hidden += [piece.effects count];
  PASS(hidden == pieces, "an area is hidden in all of them (%d)", (int)hidden);
  while ([document.commandStack canUndo])
    [document.commandStack undo];

  /* The playhead is somewhere else than the selected clip. */
  VEClip *other = [[VEClip clipWithAssetID: music.assetID] autorelease];
  other.sourceOut = 5.0;
  [timeline appendClipsToMain: @[ other ]];
  [controller refreshAfterModelChange: nil];
  [controller timelineView].selectedClipIDs = @[ clip.uniqueID ];
  [controller setPlayheadTime: 22.0];
  PASS([controller clipToZoom] == clip && [controller clipToHideIn] == clip,
       "the selected clip is meant when the playhead is elsewhere");
  [controller chooseAreaToZoomTo];
  PASS(fabs([controller playheadTime]) < 1e-6,
       "and the playhead goes to its beginning (%g)",
       [controller playheadTime]);

  [document close];
  [document release];
  [fm removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}
