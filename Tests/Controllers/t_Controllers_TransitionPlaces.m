/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A new transition goes to a cut of the storyline: at a selected clip of
 * it, or the one nearest to the playhead. A title that happens to be
 * selected does not catch it. Several selected clips get it at every cut
 * between them, and the picker, which says where it goes, can add it at
 * all cuts of the film; always as one undo step. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "MainWindowController+Validation.h"
#import "TimelineController.h"
#import "TransitionPicker.h"
#import "VECommandStack.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETransitionModel.h"
#include <unistd.h>

/* The clips with a transition behind them, by name. */
static NSString *joints(VideoDocument *document)
{
  NSMutableString *names = [NSMutableString string];
  for (VEClip *clip in document.project.timeline.mainTrack.clips)
    {
      if (clip.transitionIn != nil)
        [names appendString: @"<"];
      if (clip.transitionOut != nil)
        [names appendString: [document.project assetWithID: clip.assetID].name];
    }
  return names;
}

static NSArray<NSButton *> *tilesIn(NSView *view)
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSView *sub in [view subviews])
    {
      if ([sub isKindOfClass: [NSButton class]]
          && [sub respondsToSelector: @selector(transitionID)])
        [found addObject: sub];
      [found addObjectsFromArray: tilesIn(sub)];
    }
  return found;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  NSString *storePath = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-places-%d", (int)getpid()]];
  VERecoveryStore *store =
    [[VERecoveryStore alloc] initWithDirectory: storePath];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  MainWindowController *window = document.mainWindowController;
  TimelineController *controller = document.timelineController;
  VETimelineView *view = [controller timelineView];
  VECommandStack *stack = document.commandStack;
  VETimeline *timeline = document.project.timeline;
  TransitionPicker *picker = [TransitionPicker sharedPicker];
  NSButton *(^box)(void) = ^NSButton *{
    return [picker valueForKey: @"allCutsBox"];
  };
  VETransitionModel *dissolve = [[VETransitionModel
    transitionWithID: VETransitionDissolve durationSeconds: 1.0] autorelease];

  PASS([window reasonAgainstAction: @selector(addTransition:) tag: 0] != nil,
       "a film without clips has no place for a transition");

  NSMutableArray<NSString *> *ids = [NSMutableArray array];
  for (NSString *name in @[ @"A", @"B", @"C", @"D" ])
    {
      VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
      asset.name = name;
      asset.mediaType = VEMediaTypeImage;
      [document.project addAsset: asset];
      VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      clip.sourceOut = 4.0;
      [timeline appendClipsToMain: @[ clip ]];
      [ids addObject: clip.uniqueID];
    }
  VEClip *title = [[VEClip titleClipWithText: @"Hello"
                             durationSeconds: 3.0] autorelease];
  title.timelineStart = 4.0;
  [[timeline trackForKind: VETrackKindTitles] addClip: title];
  [view reloadData];

  /* --- the names of the transitions --- */
  [controller chooseTransition];
  NSMutableArray *cut = [NSMutableArray array], *silent = [NSMutableArray array];
  for (NSButton *tile in tilesIn([[picker valueForKey: @"panel"] contentView]))
    {
      CGFloat width = [[tile title] sizeWithAttributes:
        @{ NSFontAttributeName: [tile font] }].width;
      if (width > NSWidth([tile frame]) - 8.0)
        [cut addObject: [tile title]];
      if ([[tile toolTip] length] == 0)
        [silent addObject: [tile title]];
    }
  PASS([cut count] == 0, "every name fits on its tile (not: %s)",
       [[cut componentsJoinedByString: @", "] UTF8String]);
  PASS([silent count] == 0, "and is explained (not: %s)",
       [[silent componentsJoinedByString: @", "] UTF8String]);

  /* --- a selected title --- */
  view.selectedClipIDs = @[ title.uniqueID ];
  [controller setPlayheadTime: 4.5];
  [controller chooseTransition];
  PASS_EQUAL(picker.placeDescription, @"Between A and B",
             "the picker names the clips the transition joins");
  [controller transitionPickerDidSelectTransition: dissolve];
  PASS([joints(document) isEqual: @"A"] && title.transitionIn == nil,
       "a selected title does not catch the transition");
  [stack undo];

  /* --- one clip --- */
  view.selectedClipIDs = @[ ids[2] ];
  [controller chooseTransition];
  [controller transitionPickerDidSelectTransition: dissolve];
  PASS_EQUAL(joints(document), @"B", "at a selected clip its nearer cut");
  [stack undo];
  [controller setPlayheadTime: 11.0];
  [controller chooseTransition];
  [controller transitionPickerDidSelectTransition: dissolve];
  PASS_EQUAL(joints(document), @"C", "which may be the one behind it");
  [stack undo];

  /* --- several --- */
  view.selectedClipIDs = @[ ids[1], ids[2], ids[3], title.uniqueID ];
  [controller chooseTransition];
  PASS_EQUAL(picker.placeDescription,
             @"At the 2 cuts between the selected clips", "several are counted");
  [controller transitionPickerDidSelectTransition: dissolve];
  PASS_EQUAL(joints(document), @"BC", "and each cut between them gets it");
  [stack undo];
  PASS([joints(document) isEqual: @""] && ![stack canUndo], "in one step");

  /* --- all cuts --- */
  view.selectedClipIDs = @[];
  [controller chooseTransition];
  PASS([box() isEnabled] && [box() state] == NSOffState,
       "all cuts are offered, not presumed");
  [box() setState: NSOnState];
  [controller transitionPickerDidSelectTransition: dissolve];
  PASS_EQUAL(joints(document), @"ABC", "every cut gets the transition");
  [controller chooseTransition];
  PASS([box() state] == NSOffState, "the next time one cut is meant again");
  [box() setState: NSOnState];
  [controller transitionPickerDidSelectTransition:
    [[VETransitionModel transitionWithID: VETransitionCut
                         durationSeconds: 1.0] autorelease]];
  PASS_EQUAL(joints(document), @"", "a hard cut everywhere takes them away");
  [stack undo];
  PASS_EQUAL(joints(document), @"ABC", "undo brings them back");
  [stack undo];
  PASS_EQUAL(joints(document), @"", "or takes them away");

  /* --- one end of a clip, and the border --- */
  [controller chooseTransitionForClipWithID: ids[0] edge: VETransitionEdgeIn];
  PASS_EQUAL(picker.placeDescription, @"At the beginning of A",
             "the beginning of the film is a place too");
  [controller chooseTransitionForClipWithID: ids[2] edge: VETransitionEdgeIn];
  PASS_EQUAL(picker.placeDescription, @"Between B and C",
             "the end of one clip is the beginning of the next");
  VETransitionModel *move = nil;
  for (NSString *kind in [VETransitionModel offeredTransitionIDs])
    if (move == nil && [VETransitionModel isMoveTransitionID: kind])
      move = [[VETransitionModel transitionWithID: kind
                                  durationSeconds: 1.0] autorelease];
  move.borderWidth = 0.1;
  move.borderColorHex = @"#FF0000";
  [controller transitionPickerDidSelectTransition: move];
  VETransitionModel *added = [timeline clipWithID: ids[1]].transitionOut;
  PASS([added.transitionID isEqual: move.transitionID]
       && added.borderWidth == 0.1
       && [added.borderColorHex isEqual: @"#FF0000"],
       "the border set in the picker reaches the film");
  [stack undo];

  /* --- the picker outlives the project --- */
  [controller chooseTransition];
  [document close];
  [document release];
  [storePath retain];
  [arp release];
  arp = [NSAutoreleasePool new];
  [storePath autorelease];
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: 0.1]];
  PASS(picker.delegate == nil, "a closed project gets no transition");

  [[NSFileManager defaultManager] removeItemAtPath: storePath error: NULL];
  [arp release];
  return 0;
}
