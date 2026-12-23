/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the Clip menu does to the selected clips: one undo step for all of
 * them, a checkmark for what they have, and never an item that can be
 * chosen but does nothing. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "InspectorController.h"
#import "MainWindowController+Clips.h"
#import "VEInspectorRow.h"
#import "MainWindowController+Validation.h"
#import "TimelineController+ClipSettings.h"
#import "VEClipMenu.h"
#import "VECommandStack.h"
#import "VEEffectCatalog.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VERecoveryStore.h"
#import "VEClip+Edits.h"
#import "VEDurationDialog.h"
#import "VESpeedDialog.h"
#import "VETimeline.h"
#import "VETimelinePasteboard.h"
#import "VETimelineView.h"
#import "VETransitionModel.h"
#import "VideoDocument.h"
#include <unistd.h>

static VEMediaAsset *addAsset(VideoDocument *document, NSString *name,
                              VEMediaType type, BOOL sound)
{
  VEMediaAsset *asset = [[VEMediaAsset alloc] init];
  asset.name = name;
  asset.mediaType = type;
  asset.hasAudio = sound;
  asset.durationSeconds = 20.0;
  [document.project addAsset: asset];
  return [asset autorelease];
}

static VEClip *newClip(VEMediaAsset *asset, double seconds);

/* The menu and the inspector do what an assistant does. */
static void testVoice(VERecoveryStore *store)
{
  VideoDocument *document = [[VideoDocument alloc] init];
  document.recoveryStore = store;
  VEMediaAsset *film = addAsset(document, @"film", VEMediaTypeVideo, YES);
  film.fileURL = [NSURL fileURLWithPath:
    @"/films/Screen Recording 2026-01-31 12-34-56.mkv"];
  VEMediaAsset *sound = addAsset(document, @"voice", VEMediaTypeAudio, YES);
  sound.fileURL = [NSURL fileURLWithPath:
    @"/films/Voice 2026-01-31 12-34-56.flac"];
  VETimeline *timeline = document.project.timeline;
  VEClip *clip = newClip(film, 10.0), *voice = newClip(sound, 20.0);
  [timeline appendClipsToMain: @[ clip ]];
  [[timeline trackForKind: VETrackKindMusic] addClip: voice];
  [document makeWindowControllers];
  VETimelineView *view = [document.timelineController timelineView];
  view.selectedClipIDs = @[ clip.uniqueID ];
  [document.timelineController setSpeedForSelectedClips: 2.0];
  PASS(clip.speed == 2.0 && voice.speed == 2.0
       && fabs(voice.timelineEnd - 5.0) < 1e-6,
       "the menu takes the voice of a recording along (%g, until %g)",
       voice.speed, voice.timelineEnd);
  [document.commandStack undo];
  PASS(clip.speed == 1.0 && voice.speed == 1.0
       && fabs(voice.timelineEnd - 20.0) < 1e-6, "and back");

  InspectorController *inspector = document.inspectorController;
  [inspector showForClips: @[ clip ]];
  VEInspectorRow *row = [inspector rowNamed: @"speed"];
  [row.field setStringValue: @"4"];
  [NSApp sendAction: [row.field action] to: [row.field target]
               from: row.field];
  PASS(clip.speed == 4.0 && voice.speed == 4.0,
       "so does a speed typed in the inspector (%g, %g)", clip.speed,
       voice.speed);
  [document close];
  [document release];
}

static VEClip *newClip(VEMediaAsset *asset, double seconds)
{
  VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
  clip.sourceOut = seconds;
  return [clip autorelease];
}

/* Leaves of a menu, with the items of its submenus. */
static void collect(NSMenu *menu, NSMutableArray<NSMenuItem *> *into)
{
  for (NSMenuItem *item in [menu itemArray])
    if ([item submenu] != nil)
      collect([item submenu], into);
    else if (![item isSeparatorItem])
      [into addObject: item];
}

static NSMenuItem *speedItem(MainWindowController *window, SEL action,
                             NSInteger tag)
{
  for (NSMenuItem *item in
         [[VEClipMenu speedMenuWithTarget: window] itemArray])
    if ([item action] == action && [item tag] == tag)
      return item;
  return nil;
}

static NSInteger stateOf(MainWindowController *window, SEL action,
                         NSInteger tag)
{
  NSMenuItem *item = speedItem(window, action, tag);
  [window validateMenuItem: item];
  return [item state];
}

static BOOL possible(MainWindowController *window, SEL action, NSInteger tag)
{
  return [window reasonAgainstAction: action tag: tag] == nil;
}

static void type(NSTextField *field, NSString *text)
{
  [field setStringValue: text];
  [(NSObject *)[field delegate]
    performSelector: @selector(controlTextDidChange:)
         withObject:
      [NSNotification notificationWithName: NSControlTextDidChangeNotification
                                    object: field]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [VETimelinePasteboard setPasteboardName:
    [NSString stringWithFormat: @"VideoEditTest%d", getpid()]];
  [NSApplication sharedApplication];

  VideoDocument *document = [VideoDocument new];
  NSString *storePath = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-clips-%d", (int)getpid()]];
  VERecoveryStore *store =
    [[VERecoveryStore alloc] initWithDirectory: storePath];
  document.recoveryStore = store;
  testVoice(store);
  [store release];
  [document makeWindowControllers];
  MainWindowController *window = document.mainWindowController;
  TimelineController *controller = document.timelineController;
  VETimelineView *view = [controller timelineView];
  VECommandStack *stack = document.commandStack;
  VETimeline *timeline = document.project.timeline;

  /* --- an empty project --- */
  PASS(!possible(window, @selector(showExportPanel:), 0)
       && !possible(window, @selector(selectAll:), 0)
       && !possible(window, @selector(goToEnd:), 0)
       && !possible(window, @selector(toggleTimelinePlayback:), 0)
       && !possible(window, @selector(splitAtPlayhead:), 0)
       && !possible(window, @selector(undo:), 0),
       "an empty project has nothing to export, select, play, split or undo");
  PASS(possible(window, @selector(importMedia:), 0)
       && possible(window, @selector(addTitle:), 0)
       && possible(window, @selector(addTrack:), VETrackKindMusic),
       "but media, titles and tracks can be added");

  VEMediaAsset *video = addAsset(document, @"beach", VEMediaTypeVideo, YES);
  VEMediaAsset *photo = addAsset(document, @"photo", VEMediaTypeImage, NO);
  photo.width = 400;
  photo.height = 300;
  VEMediaAsset *song = addAsset(document, @"song", VEMediaTypeAudio, YES);
  VEClip *a = newClip(video, 4.0), *b = newClip(video, 6.0);
  VEClip *c = newClip(photo, 5.0);
  [timeline appendClipsToMain: @[ a, b, c ]];
  VEClip *music = newClip(song, 12.0);
  [[timeline trackForKind: VETrackKindMusic] addClip: music];
  VEClip *title = [VEClip titleClipWithText: @"T" durationSeconds: 2.0];
  title.timelineStart = 11.0;
  [[timeline trackForKind: VETrackKindTitles] addClip: title];
  [title release];
  NSString *idA = a.uniqueID, *idB = b.uniqueID, *idC = c.uniqueID;
  NSString *idTitle = title.uniqueID, *idMusic = music.uniqueID;
#define CLIP(id) [timeline clipWithID: id]
  [view reloadData];
  PASS(possible(window, @selector(showExportPanel:), 0)
       && possible(window, @selector(toggleTimelinePlayback:), 0),
       "a film can be played and exported");

  /* --- speed on several clips --- */
  view.selectedClipIDs = @[];
  PASS(!possible(window, @selector(setClipSpeed:), 200),
       "without a selection there is no clip to change");
  view.selectedClipIDs = @[ idC, idTitle ];
  PASS(!possible(window, @selector(setClipSpeed:), 200)
       && !possible(window, @selector(showSpeedMenu:), 0),
       "a photo and a title have no speed");

  view.selectedClipIDs = @[ idA, idB, idC ];
  PASS(stateOf(window, @selector(setClipSpeed:), 100) == NSOnState
       && stateOf(window, @selector(setClipSpeed:), 200) == NSOffState,
       "clips start at normal speed");
  [window setClipSpeed: speedItem(window, @selector(setClipSpeed:), 200)];
  PASS(CLIP(idA).speed == 2.0 && CLIP(idB).speed == 2.0
       && CLIP(idC).speed == 1.0,
       "2x applies to both videos and leaves the photo alone");
  PASS(fabs(CLIP(idB).timelineStart - 2.0) < 1e-9
       && fabs(CLIP(idC).timelineStart - 5.0) < 1e-9,
       "the clips behind move up");
  PASS(fabs(CLIP(idTitle).timelineStart - 6.0) < 1e-9,
       "and so does the title over them (%g)", CLIP(idTitle).timelineStart);
  PASS(stateOf(window, @selector(setClipSpeed:), 200) == NSOnState,
       "the menu checks 2x");
  PASS_EQUAL([stack topUndoCommandName], @"Change Speed", "undo names it");
  [stack undo];
  PASS(CLIP(idA).speed == 1.0 && CLIP(idB).speed == 1.0
       && fabs(CLIP(idC).timelineStart - 10.0) < 1e-9
       && fabs(CLIP(idTitle).timelineStart - 11.0) < 1e-9 && ![stack canUndo],
       "one undo takes all of it back");
  [stack redo];
  PASS(CLIP(idA).speed == 2.0 && CLIP(idB).speed == 2.0
       && fabs(CLIP(idTitle).timelineStart - 6.0) < 1e-9,
       "and one redo brings it back");
  [stack undo];

  view.selectedClipIDs = @[ idA ];
  [controller setSpeedForSelectedClips: 0.5];
  view.selectedClipIDs = @[ idA, idB ];
  PASS(stateOf(window, @selector(setClipSpeed:), 50) == NSMixedState
       && stateOf(window, @selector(setClipSpeed:), 100) == NSMixedState
       && stateOf(window, @selector(setClipSpeed:), 200) == NSOffState,
       "different speeds show as mixed");
  [window toggleClipReversed:
    speedItem(window, @selector(toggleClipReversed:), 0)];
  PASS(CLIP(idA).isReversed && CLIP(idB).isReversed,
       "both can be played backwards");
  PASS(stateOf(window, @selector(toggleClipReversed:), 0) == NSOnState,
       "which the menu shows");
  [window toggleClipReversed:
    speedItem(window, @selector(toggleClipReversed:), 0)];
  PASS(!CLIP(idA).isReversed && !CLIP(idB).isReversed, "and forwards again");
  PASS(CLIP(idA).keepsPitch, "the pitch is kept");
  [window toggleClipKeepsPitch:
    speedItem(window, @selector(toggleClipKeepsPitch:), 0)];
  PASS(!CLIP(idA).keepsPitch && !CLIP(idB).keepsPitch, "until told not to");
  PASS_EXCEPTION([controller setSpeedForSelectedClips: 0.0],
                 NSInvalidArgumentException, "a speed of nothing is refused");
  while ([stack canUndo])
    [stack undo];

  /* --- the badge --- */
  VETrack *main = timeline.mainTrack;
  PASS(NSIsEmptyRect([view speedBadgeRectForClip: CLIP(idA) inTrack: main]),
       "a clip at normal speed has no badge");
  view.selectedClipIDs = @[ idA ];
  [controller setSpeedForSelectedClips: 0.5];
  NSRect badge = [view speedBadgeRectForClip: CLIP(idA) inTrack: main];
  PASS(!NSIsEmptyRect(badge)
       && NSContainsRect([view.layout clipRectForClip: CLIP(idA) inTrack: main],
                         badge),
       "a slow one has, inside of it");
  PASS(NSIsEmptyRect([view voiceBadgeRectForClip: CLIP(idA) inTrack: main]),
       "Enhance Voice is off and shows nothing");
  [controller setEnhancesVoiceForSelectedClips: YES];
  NSRect voice = [view voiceBadgeRectForClip: CLIP(idA) inTrack: main];
  PASS(!NSIsEmptyRect(voice) && NSMaxX(voice) < NSMinX(badge),
       "switched on it has a badge beside the one for the speed");
  PASS([[view view: view stringForToolTip: 0
             point: NSMakePoint(NSMidX(voice), NSMidY(voice)) userData: NULL]
         rangeOfString: @"Enhance Voice"].length > 0, "that says what it is");
  [view display];
  [stack undo];
  [stack undo];

  /* --- the speed dialog --- */
  VESpeedDialog *dialog = [[VESpeedDialog alloc] initWithSpeed: 1.0
                                                    keepsPitch: YES
                                                 sourceSeconds: 10.0
                                                     clipCount: 2
                                                  minimumSpeed: VESlowestSpeed
                                                  maximumSpeed: VEFastestSpeed
                                                           fps: 25.0];
  PASS_EQUAL([dialog.durationField stringValue], @"10",
             "it starts with the time the clips take now");
  type(dialog.speedField, @"2,5");
  PASS_EQUAL([dialog.durationField stringValue], @"4",
             "typing a speed shows the new time");
  type(dialog.durationField, @"0:20");
  PASS_EQUAL([dialog.speedField stringValue], @"0.5",
             "typing a time shows the speed");
  PASS(dialog.speed == 0.5 && [dialog.okButton isEnabled], "and gives it");
  type(dialog.speedField, @"1000");
  PASS(![dialog.okButton isEnabled], "what is too fast cannot be confirmed");
  type(dialog.speedField, @"fast");
  PASS(![dialog.okButton isEnabled], "nor what is no number");
  type(dialog.speedField, @"3x");
  PASS([dialog.okButton isEnabled] && dialog.speed == 3.0, "3x is one");
  [dialog release];

  /* --- the length of what stands still --- */
  VEDurationDialog *length = [[VEDurationDialog alloc] initWithSeconds: 5.0
    clipCount: 2 minimum: 0.1 maximum: 3600.0 fps: 25.0];
  PASS_EQUAL([length.field stringValue], @"5", "the present length is offered");
  type(length.field, @"2,5");
  PASS(length.seconds == 2.5 && [length.okButton isEnabled], "2,5 is a length");
  type(length.field, @"0");
  PASS(![length.okButton isEnabled], "no time at all is none");
  [length release];
  view.selectedClipIDs = @[ idA ];
  PASS(!possible(window, @selector(showDurationDialog:), 0),
       "a video has its speed instead");
  view.selectedClipIDs = @[ idA, idC, idTitle ];
  PASS(possible(window, @selector(showDurationDialog:), 0)
       && [[controller selectedClipsWithoutSpeed] count] == 2,
       "photos and titles can be seen as long as one likes");
  [controller setDuration: 7.0 forClips: [controller selectedClipsWithoutSpeed]
                    named: @"Change Duration"];
  PASS(fabs([CLIP(idC) timelineDuration] - 7.0) < 1e-9
       && fabs([CLIP(idTitle) timelineDuration] - 7.0) < 1e-9
       && fabs([CLIP(idA) timelineDuration] - 4.0) < 1e-9,
       "which leaves the video alone");
  [stack undo];
  PASS(fabs([CLIP(idC) timelineDuration] - 5.0) < 1e-9
       && fabs([CLIP(idTitle) timelineDuration] - 2.0) < 1e-9
       && ![stack canUndo], "in one step");

  /* --- all as long as the first, or as long as they can be --- */
  view.selectedClipIDs = @[ idA, idB ];
  VEClip *whole = CLIP(idB);
  [controller setDuration: 30.0 forClips: @[ whole ] named: @"Longer"];
  PASS(fabs([CLIP(idB) timelineDuration] - 20.0) < 1e-9,
       "no video is longer than its media (%g)",
       [CLIP(idB) timelineDuration]);
  [stack undo];
  [controller setDuration: 4.0 forClips: @[ CLIP(idB) ] named: @"Same"];
  PASS(!possible(window, @selector(matchDurations:), 0),
       "clips of one length have nothing to match");
  [stack undo];

  /* --- a photo of another shape than the film --- */
  NSMenuItem *fit = [[[NSMenuItem alloc] initWithTitle: @""
    action: @selector(setClipFillsFrame:) keyEquivalent: @""] autorelease];
  NSMenuItem *fill = [[fit copy] autorelease];
  [fill setTag: YES];
  view.selectedClipIDs = @[ idA ];
  PASS(!possible(window, @selector(setClipFillsFrame:), YES),
       "a clip with the shape of the film cannot fill it more");
  view.selectedClipIDs = @[ idC, idA ];
  PASS(possible(window, @selector(setClipFillsFrame:), YES)
       && [window stateOfItem: fit] == NSOnState,
       "a photo of 4:3 is fitted into a film of 16:9");
  [window setClipFillsFrame: fill];
  PASS(CLIP(idC).fillsFrame && !CLIP(idA).fillsFrame
       && [window stateOfItem: fill] == NSOnState, "or fills it");
  [stack undo];
  PASS(!CLIP(idC).fillsFrame, "and back");

  /* --- one look takes the place of another --- */
  view.selectedClipIDs = @[ idA ];
  [controller addEffectWithIDToSelectedClips: @"blur" file: nil];
  [controller addEffectWithIDToSelectedClips: @"sepia" file: nil];
  [controller addEffectWithIDToSelectedClips: @"contrast" file: nil];
  [controller addEffectWithIDToSelectedClips: @"black-white" file: nil];
  PASS_EQUAL([[CLIP(idA).effects valueForKey: @"effectID"]
               componentsJoinedByString: @" "], @"blur black-white contrast",
             "black and white replaces sepia");
  for (int i = 0; i < 4; i++)
    [stack undo];
  PASS([CLIP(idA).effects count] == 0, "and all are undone");

  /* --- music that ends with the film --- */
  view.selectedClipIDs = @[ idMusic ];
  PASS(!possible(window, @selector(endClipsWithFilm:), 0),
       "music that is shorter than the film cannot end with it");
  [controller setDuration: 19.0 forClips: @[ CLIP(idMusic) ] named: @"Longer"];
  view.selectedClipIDs = @[ idMusic, idA ];
  PASS(possible(window, @selector(endClipsWithFilm:), 0),
       "music that goes on after it can");
  [window endClipsWithFilm: nil];
  PASS(fabs(CLIP(idMusic).timelineEnd - 15.0) < 1e-9
       && CLIP(idMusic).fadeOutSeconds == 2.0
       && fabs([CLIP(idA) timelineDuration] - 4.0) < 1e-9,
       "it stops after the last picture and fades out (%g)",
       CLIP(idMusic).timelineEnd);
  PASS(!possible(window, @selector(endClipsWithFilm:), 0), "once is enough");
  [stack undo];
  PASS(fabs([CLIP(idMusic) timelineDuration] - 19.0) < 1e-9
       && CLIP(idMusic).fadeOutSeconds == 0.0, "in one step");
  [stack undo];

  /* --- every item that can be chosen changes something, and undo takes it
   * back --- */
  NSArray *opensPanel = @[ @"showSpeedDialog:", @"addTransition:",
    @"chooseClipTransition:", @"replaceMedia:", @"copy:",
    @"showClipInInspector:", @"editClipTitle:" ];
  [VETimelinePasteboard copyClips: @[ CLIP(idB) ]];
  NSArray *selections = @[ @[ idA ], @[ idA, idB ], @[ idMusic ],
                           @[ idTitle ], @[ idC ],
                           @[ idC, idTitle ], @[ idMusic, idA ] ];
  NSMutableArray *idle = [NSMutableArray array];
  NSMutableArray *lost = [NSMutableArray array];
  NSUInteger tried = 0;
  for (NSArray *selection in selections)
    {
      NSMutableArray<NSMenuItem *> *items = [NSMutableArray array];
      NSMenu *menu = [[NSMenu alloc] initWithTitle: @""];
      [VEClipMenu addItemsToMenu: menu];
      collect(menu, items);
      for (NSMenuItem *item in items)
        {
          NSAutoreleasePool *pool = [NSAutoreleasePool new];
          view.selectedClipIDs = selection;
          [controller setPlayheadTime: 1.0];
          NSString *action = NSStringFromSelector([item action]);
          BOOL file = [[item title] hasSuffix: @"..."];
          if ([window validateMenuItem: item] && [item state] != NSOnState
              && !file && ![opensPanel containsObject: action])
            {
              id before = [timeline serializedRepresentation];
              tried++;
              [window performSelector: [item action] withObject: item];
              NSString *what = [NSString stringWithFormat: @"%@ on %lu",
                [item title],
                (unsigned long)[selections indexOfObject: selection]];
              if ([before isEqual: [timeline serializedRepresentation]])
                [idle addObject: what];
              while ([stack canUndo])
                [stack undo];
              if (![before isEqual: [timeline serializedRepresentation]])
                [lost addObject: what];
            }
          [pool release];
        }
      [menu release];
    }
  PASS(tried > 100, "most items can be chosen for some clip (%lu)",
       (unsigned long)tried);
  PASS([idle count] == 0, "none of them does nothing (%s)",
       [[idle componentsJoinedByString: @", "] UTF8String]);
  PASS([lost count] == 0, "and all are taken back (not: %s)",
       [[lost componentsJoinedByString: @", "] UTF8String]);

  /* --- an effect from the menu can be seen --- */
  NSMutableArray *unseen = [NSMutableArray array];
  view.selectedClipIDs = @[ idA ];
  for (VEEffectDefinition *effect in [VEEffectCatalog allEffects])
    {
      /* A look is there completely when it is new. */
      if ([effect.parameters count] == 0
          || effect.category == VEEffectCategoryLook
          || [@[ @"mask", @"mosaic", @"clicks" ]
               containsObject: effect.effectID])
        continue;
      [controller addEffectWithIDToSelectedClips: effect.effectID file: nil];
      if ([[(VEEffect *)[CLIP(idA).effects lastObject] params] isEqual:
             [[VEEffectCatalog freshEffectWithID: effect.effectID] params]])
        [unseen addObject: effect.effectID];
      [stack undo];
    }
  PASS([unseen count] == 0,
       "no effect starts with values that leave the picture as it is (%s)",
       [[unseen componentsJoinedByString: @", "] UTF8String]);

  /* --- cut, paste, split --- */
  view.selectedClipIDs = @[ idTitle, idMusic, idA ];
  [controller setPlayheadTime: 0.0];
  [window cut: nil];
  PASS(CLIP(idA) == nil && CLIP(idTitle) == nil && CLIP(idMusic) == nil,
       "cut takes the clips away");
  [window paste: nil];
  PASS([timeline.mainTrack.clips count] == 3
       && [[timeline trackForKind: VETrackKindTitles].clips count] == 1
       && [[timeline trackForKind: VETrackKindMusic].clips count] == 1,
       "and paste puts each back on a track of its kind");
  while ([stack canUndo])
    [stack undo];
  view.selectedClipIDs = @[];
  [controller setPlayheadTime: 1.0];
  PASS(possible(window, @selector(splitAtPlayhead:), 0),
       "without a selection the clip in the viewer can be split");
  [window splitAtPlayhead: nil];
  PASS([timeline.mainTrack.clips count] == 4
       && [[timeline trackForKind: VETrackKindMusic].clips count] == 1,
       "and only that");
  [stack undo];

  /* --- the playhead --- */
  [controller setPlayheadTime: 0.0];
  PASS(!possible(window, @selector(goToStart:), 0)
       && !possible(window, @selector(goToPreviousEdit:), 0)
       && !possible(window, @selector(goToPreviousFrame:), 0)
       && !possible(window, @selector(goToNextMarker:), 0)
       && possible(window, @selector(goToNextEdit:), 0),
       "at the start there is no way back");
  [controller goToNextFrame: nil];
  PASS(fabs([controller playheadTime]
            - 1.0 / document.project.settings.fps) < 1e-9, "one frame on");
  [controller goToPreviousFrame: nil];
  PASS([controller playheadTime] < 1e-9, "one frame back");

  NSMenuItem *second = [[NSMenuItem alloc]
    initWithTitle: @"" action: @selector(setGridInterval:) keyEquivalent: @""];
  [second setTag: 100];
  [window setGridInterval: second];
  [window validateMenuItem: second];
  PASS(view.gridInterval == 1.0 && [second state] == NSOnState,
       "a grid of one second is one second wide, and checked");
  [second release];

  /* --- an effect from the menu is where one can see it --- */
  NSArray *selection = [[view.selectedClipIDs copy] autorelease];
  view.selectedClipIDs = @[ idA ];
  [controller timelineViewDidChangeSelection: view];
  NSMenuItem *crop = [[NSMenuItem alloc]
    initWithTitle: @"" action: @selector(toggleClipEffect:) keyEquivalent: @""];
  [crop setRepresentedObject: @"crop"];
  [window toggleClipEffect: crop];
  [crop release];
  NSView *add =
    [document.inspectorController rowNamed: @"effects.add"].button;
  PASS(add != nil && !NSIsEmptyRect([add visibleRect]),
       "the inspector shows the settings of a new effect (%s)",
       [NSStringFromRect([add visibleRect]) UTF8String]);
  view.selectedClipIDs = selection;
  [controller timelineViewDidChangeSelection: view];

  /* --- a closed project --- */
  [controller retain];
  [controller showSpeedDialog];
  [document close];
  [document release];
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: 0.2]];
  PASS([[controller selectedClipsWithSpeed] count] == 0,
       "a dialog that was still to come finds the project gone");
  [controller release];

  [[NSFileManager defaultManager] removeItemAtPath: storePath error: NULL];
  [arp release];
  return 0;
}
