/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the inspector shows for no clip, one clip and several, how its rows
 * are laid out, what can be typed into them and what it keeps hold of. That
 * every control can be undone is the business of t_Controllers_UndoAudit.
 * Needs DISPLAY: the rows are real AppKit views. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "InspectorController.h"
#import "TimelineController.h"
#import "VETimelineView.h"
#import "VEInspectorRow.h"
#import "VEApplication.h"
#import "VideoDocument.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "MainWindowController.h"
#import "VEFrameSizeDialog.h"
#import "VEMediaEngine.h"
#import "VEEffect.h"
#import "VEAudioEffect.h"
#import "VEEffectCatalog.h"
#import "VETrack.h"
#import "VETransitionModel.h"
#import "TimelineController+ClipSettings.h"
#import "VEKeyframes.h"
#import "VECommandStack.h"
#import "VEProjectSettings.h"
#import "VEProxyManager.h"
#import "VERecoveryStore.h"
#include <unistd.h>

@interface InspectorController (Testing)
- (void)addAudioEffectOfType:(NSMenuItem *)sender;
@end

static NSString * const kOpenSections = @"InspectorOpenSections";

static InspectorController *inspector;

static BOOL shows(NSString *section)
{
  for (VEInspectorSection *each in [inspector sections])
    if ([each.identifier isEqualToString: section])
      return YES;
  return NO;
}

static void type(NSString *row, NSString *text)
{
  NSTextField *field = [inspector rowNamed: row].field;
  [field setStringValue: text];
  [field sendAction: [field action] to: [field target]];
}

static void drag(NSString *row, double value)
{
  NSSlider *slider = [inspector rowNamed: row].slider;
  [slider setDoubleValue: value];
  [slider sendAction: [slider action] to: [slider target]];
}

static void choose(NSString *row, NSString *title)
{
  NSPopUpButton *popup = [inspector rowNamed: row].popup;
  PASS([popup indexOfItemWithTitle: title] >= 0, "%s offers %s",
       [row UTF8String], [title UTF8String]);
  [popup selectItemWithTitle: title];
  [popup sendAction: [popup action] to: [popup target]];
}

static void tick(NSString *row, BOOL on)
{
  NSButton *button = [inspector rowNamed: row].button;
  [button setState: on ? NSOnState : NSOffState];
  [button sendAction: [button action] to: [button target]];
}

/* The header button of a section with this action, or nil. */
static NSButton *headerButton(NSString *title, SEL action)
{
  NSView *rows = [(NSScrollView *)[inspector panel] documentView];
  NSButton *triangle = nil;
  for (NSView *view in [rows subviews])
    if ([view isKindOfClass: [NSButton class]]
        && [(NSButton *)view action] == @selector(toggleSection:)
        && [[(NSButton *)view title] isEqualToString: title])
      triangle = (NSButton *)view;
  if (action == @selector(toggleSection:) || triangle == nil)
    return triangle;
  for (NSView *view in [rows subviews])
    if ([view isKindOfClass: [NSButton class]]
        && [(NSButton *)view action] == action
        && fabs(NSMidY([view frame]) - NSMidY([triangle frame])) < 4.0)
      return (NSButton *)view;
  return nil;
}

static void letItFollow(void)
{
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

static void openEverything(void)
{
  for (int depth = 0; depth < 2; depth++)
    for (VEInspectorSection *section in [inspector sections])
      [inspector setSection: section.identifier open: YES];
}

/* No label in a box, nothing wider than what is visible, nothing on top of
 * something else, and a word about every control. */
static void checkRows(NSString *what)
{
  NSScrollView *panel = (NSScrollView *)[inspector panel];
  NSMutableArray *views = [NSMutableArray array];
  for (NSView *view in [[panel documentView] subviews])
    if (![view isHidden])
      [views addObject: view];
  double visible = NSWidth([[panel contentView] bounds]);
  NSUInteger boxed = 0, silent = 0, overlapping = 0, narrow = 0;
  NSMutableArray *bad = [NSMutableArray array];
  double right = 0.0;
  for (NSUInteger i = 0; i < [views count]; i++)
    {
      NSView *view = views[i];
      right = MAX(right, NSMaxX([view frame]));
      if ([view isKindOfClass: [NSTextField class]])
        {
          NSTextField *field = (NSTextField *)view;
          /* A field that cannot be changed now keeps its frame and is not
           * a label; only the desktop's theme takes its background away. */
          BOOL fieldAtRest = [field isBezeled] && ![field isEnabled];
          if (![field isEditable] && [field drawsBackground] && !fieldAtRest)
            {
              boxed++;
              [bad addObject: [NSString stringWithFormat: @"boxed \"%@\"",
                                        [field stringValue]]];
            }
          if (![field isEditable] && ![[field cell] wraps]
              && [[field cell] cellSize].width > NSWidth([field frame]) + 0.5)
            {
              narrow++;
              [bad addObject: [field stringValue]];
            }
        }
      if ([view isKindOfClass: [NSButton class]]
          && ![view isKindOfClass: [NSPopUpButton class]]
          && [[(NSButton *)view cell] cellSize].width
               > NSWidth([view frame]) + 0.5)
        {
          narrow++;
          [bad addObject: [(NSButton *)view title]];
        }
      if ([view isKindOfClass: [NSControl class]]
          && [(NSControl *)view action] != NULL
          && [[view toolTip] length] == 0)
        {
          silent++;
          [bad addObject: [(NSButton *)view title]];
        }
      for (NSUInteger j = i + 1; j < [views count]; j++)
        {
          NSRect both = NSIntersectionRect([view frame], [views[j] frame]);
          if (NSWidth(both) > 0.5 && NSHeight(both) > 0.5)
            {
              overlapping++;
              [bad addObject: [NSString stringWithFormat: @"%@ and %@", view,
                                        views[j]]];
            }
        }
    }
  const char *bads = [[bad componentsJoinedByString: @"; "] UTF8String];
  PASS([views count] > 0 && right <= visible - 8.0 + 0.01,
       "%s: no row reaches into the right margin (%.3f, visible %.3f)",
       [what UTF8String], right, visible);
  PASS(boxed == 0, "%s: no label sits in a box (%lu do: %s)",
       [what UTF8String], (unsigned long)boxed, bads);
  PASS(narrow == 0, "%s: every text has room (%s)", [what UTF8String], bads);
  PASS(silent == 0, "%s: every control explains itself (%s)",
       [what UTF8String], bads);
  PASS(overlapping == 0, "%s: nothing covers anything else (%s)",
       [what UTF8String], bads);
}

static void addAsset(VideoDocument *document, NSString *name,
                     VEMediaType type)
{
  VEMediaAsset *asset = [[[VEMediaAsset alloc] init] autorelease];
  asset.uniqueID = name;
  asset.name = name;
  asset.mediaType = type;
  asset.durationSeconds = 20.0;
  asset.hasAudio = YES;
  [document.project addAsset: asset];
}

static VEClip *addClip(VideoDocument *document, VETrackKind kind,
                       double seconds)
{
  VEClip *clip = [[VEClip clipWithAssetID:
    kind == VETrackKindMusic ? @"music" : @"asset"] autorelease];
  clip.sourceOut = seconds;
  if (kind == VETrackKindMain)
    [document.project.timeline appendClipsToMain: @[ clip ]];
  else
    [[document.project.timeline trackForKind: kind] addClip: clip];
  return clip;
}

/* The timeline says what is selected, and says it again after a change. */
static void selectClips(VideoDocument *document, NSArray<VEClip *> *clips)
{
  [document.timelineController timelineView].selectedClipIDs =
    [clips valueForKey: @"uniqueID"];
  [inspector showForClips: clips];
}

static void testSections(VideoDocument *document, VEClip *clip)
{
  selectClips(document, @[ clip ]);
  NSMutableArray *order = [NSMutableArray array];
  for (VEInspectorSection *section in [inspector sections])
    if (section.parentIdentifier == nil)
      [order addObject: section.identifier];
  PASS_EQUAL(order, (@[ @"clip", @"speed", @"picture", @"sound",
                        @"effects" ]),
             "the sections stand in the order people need them");
  PASS([inspector isSectionOpen: @"speed"]
       && [inspector isSectionOpen: @"sound"]
       && ![inspector isSectionOpen: @"picture.more"]
       && ![inspector isSectionOpen: @"sound.more"],
       "what is used often is open, what is not is closed");
  PASS([inspector rowNamed: @"volume"].slider != nil
       && [inspector rowNamed: @"gain"].slider == nil,
       "and a closed section has no controls");

  letItFollow();
  [headerButton(@"Audio", @selector(toggleSection:)) performClick: nil];
  letItFollow();
  PASS([inspector rowNamed: @"volume"].slider == nil,
       "a click on its triangle closes a section");
  VEClip *other = addClip(document, VETrackKindMain, 3.0);
  selectClips(document, @[ other ]);
  PASS(![inspector isSectionOpen: @"sound"],
       "which stays closed for the next clip");
  InspectorController *next = [InspectorController new];
  next.document = document;
  [next showForClip: other];
  PASS(![next isSectionOpen: @"sound"], "and in the next window");
  [next release];
  letItFollow();
  [headerButton(@"Audio", @selector(toggleSection:)) performClick: nil];
  letItFollow();
  PASS([inspector rowNamed: @"volume"].slider != nil,
       "until it is opened again");

  /* Reset */
  selectClips(document, @[ clip ]);
  NSButton *reset = headerButton(@"Audio", @selector(resetSection:));
  PASS(reset != nil && ![reset isEnabled],
       "there is nothing to reset in an untouched clip");
  drag(@"volume", 50.0);
  tick(@"muted", YES);
  letItFollow();
  reset = headerButton(@"Audio", @selector(resetSection:));
  PASS([reset isEnabled] && clip.volume == 0.5 && clip.muted,
       "after a change there is");
  [reset performClick: nil];
  letItFollow();
  PASS(clip.volume == 1.0 && !clip.muted,
       "and Reset takes back the whole section");
  [document.commandStack undo];
  PASS(clip.volume == 0.5 && clip.muted, "in one step");
  [document.commandStack undo];
  [document.commandStack undo];
}

static void testTyping(VideoDocument *document, VEClip *clip)
{
  selectClips(document, @[ clip ]);
  type(@"volume", @"50");
  PASS(clip.volume == 0.5, "a number can be typed (%g)", clip.volume);
  type(@"volume", @"62,5 %");
  PASS(fabs(clip.volume - 0.625) < 1e-9,
       "with its unit and a decimal comma (%g)", clip.volume);
  type(@"volume", @"loud");
  PASS(fabs(clip.volume - 0.625) < 1e-9, "nonsense changes nothing");
  PASS([[inspector rowNamed: @"volume"].field doubleValue] > 60.0,
       "and the field says again what is the case (%s)",
       [[[inspector rowNamed: @"volume"].field stringValue] UTF8String]);
  type(@"volume", @"900");
  PASS(clip.volume == 2.0, "what is too much becomes the most (%g)",
       clip.volume);
  while ([document.commandStack canUndo])
    [document.commandStack undo];
  letItFollow();

  choose(@"speed.preset", @"2x");
  letItFollow();
  PASS(clip.speed == 2.0, "a common speed can be chosen (%g)", clip.speed);
  PASS([[inspector rowNamed: @"speed"].field doubleValue] == 2.0,
       "and the number follows");
  type(@"speed", @"3");
  letItFollow();
  PASS(clip.speed == 3.0, "any other can be typed (%g)", clip.speed);
  PASS_EQUAL([[inspector rowNamed: @"speed.preset"].popup titleOfSelectedItem],
             @"Custom", "and is called custom");
  tick(@"reversed", YES);
  tick(@"keepsPitch", NO);
  PASS(clip.isReversed && !clip.keepsPitch,
       "a clip can run backwards and let its pitch follow the speed");
  while ([document.commandStack canUndo])
    [document.commandStack undo];
  letItFollow();

  clip.frozen = YES;
  selectClips(document, @[ clip ]);
  BOOL offers = NO;
  for (NSString *row in @[ @"speed", @"speed.preset", @"reversed" ])
    offers = offers || [[inspector rowNamed: row].slider isEnabled]
             || [[inspector rowNamed: row].popup isEnabled]
             || [[inspector rowNamed: row].button isEnabled];
  PASS(!offers, "a freeze frame offers no speed or direction to change");
  clip.frozen = NO;

  VEClip *music = addClip(document, VETrackKindMusic, 4.0);
  music.timelineStart = 1.0;
  selectClips(document, @[ music ]);
  PASS(!shows(@"picture"), "sound has no picture to set");
  type(@"start", @"00:00:02:00");
  PASS(fabs(music.timelineStart - 2.0) < 1e-6,
       "typing a start moves the clip there (%g)", music.timelineStart);
  letItFollow();
  type(@"duration", @"00:00:03:00");
  PASS(fabs([music timelineDuration] - 3.0) < 1e-6,
       "typing a duration trims it (%g)", [music timelineDuration]);
  letItFollow();
  type(@"duration", @"tomorrow");
  PASS(fabs([music timelineDuration] - 3.0) < 1e-6,
       "a time that is not a time changes nothing");
  PASS_EQUAL([[inspector rowNamed: @"duration"].field stringValue],
             @"00:00:03:00", "and the field says what the clip is again");
  selectClips(document, @[ clip ]);
  PASS(![[inspector rowNamed: @"start"].field isEditable],
       "a clip in the storyline cannot be placed by hand");
}

static void testPlacing(VideoDocument *document)
{
  VEClip *overlay = addClip(document, VETrackKindOverlay, 2.0);
  selectClips(document, @[ overlay ]);
  PASS([inspector isSectionOpen: @"overlay.place"],
       "size and position of a clip above the storyline are in reach");
  drag(@"scaleKeyframes", 50.0);
  letItFollow();
  PASS([overlay.scaleKeyframes valueAtTime: 0] == 0.5, "it can be sized");
  drag(@"rotationKeyframes", 90.0);
  letItFollow();
  PASS([overlay.rotationKeyframes valueAtTime: 1.0] == 90.0,
       "and turned, for its whole length");
  [document.commandStack undo];
  [document.commandStack undo];
  PASS(overlay.scaleKeyframes.isEmpty && overlay.rotationKeyframes.isEmpty,
       "and both can be undone");
}

static void testFades(VideoDocument *document, VEClip *clip)
{
  selectClips(document, @[ clip ]);
  drag(@"fadeInSeconds", 1.0);
  letItFollow();
  PASS(clip.fadeInSeconds == 1.0 && clip.opacityFadeInDuration == 0.0,
       "the fade among the sound settings fades the sound");
  drag(@"opacityFadeInDuration", 0.5);
  letItFollow();
  PASS(clip.fadeInSeconds == 1.0 && clip.opacityFadeInDuration == 0.5,
       "the one among the picture settings the picture");
  PASS(![[inspector rowNamed: @"fadeInSeconds"].label
          isEqualToString: [inspector rowNamed: @"opacityFadeInDuration"].label],
       "and they are called differently");
  [document.commandStack undo];
  [document.commandStack undo];
}

static void testEffects(VideoDocument *document, VEClip *clip)
{
  selectClips(document, @[ clip ]);
  [inspector addEffectWithID: @"grade"];
  letItFollow();
  NSString *blue = nil, *red = nil;
  for (VEInspectorSection *section in [inspector sections])
    for (VEInspectorRow *row in section.rows)
      {
        if ([row.identifier hasSuffix: @".gain-b"])
          blue = row.identifier;
        if ([row.identifier hasSuffix: @".lift-r"])
          red = row.identifier;
      }
  PASS(blue != nil && red != nil,
       "every number of an effect has a row of its own");
  NSSlider *slider = [inspector rowNamed: blue].slider;
  drag(blue, [slider maxValue]);
  letItFollow();
  PASS([[clip.effects lastObject] valueForParameterNamed: @"gain-b"] == 3.0
       && [[clip.effects lastObject] valueForParameterNamed: @"lift-r"] == 0.0,
       "moving one changes that number and no other");
  [document.commandStack undo];
  [document.commandStack undo];
  PASS([clip.effects count] == 0, "an added effect can be undone");

  VEEffect *table = [[[VEEffectCatalog freshEffectWithID: @"lut"] copy]
                      autorelease];
  table.filePath = @"/tmp/one.cube";
  [clip.effects addObject: table];
  selectClips(document, @[ clip ]);
  [inspector setFile: @"/tmp/two.cube" forEffectAtIndex: 0];
  PASS_EQUAL(clip.effects[0].filePath, @"/tmp/two.cube",
             "a lookup table can be given another file");
  [document.commandStack undo];
  PASS_EQUAL(clip.effects[0].filePath, @"/tmp/one.cube",
             "and get the first one back");
  [clip.effects removeAllObjects];
  letItFollow();
}

static NSArray *effectIDs(VEClip *clip)
{
  return [clip.effects valueForKey: @"effectID"];
}

/* Switching off keeps the numbers, and the order can be changed. */
static void testOrderOfEffects(VideoDocument *document, VEClip *clip)
{
  selectClips(document, @[ clip ]);
  for (NSString *effectID in @[ @"grade", @"blur", @"crop" ])
    [inspector addEffectWithID: effectID];
  letItFollow();
  NSArray *order = @[ @"grade", @"blur", @"crop" ];
  PASS_EQUAL(effectIDs(clip), order, "effects are in the order they were added");

  VEInspectorRow *blur = [inspector rowNamed: @"effect.1.blur"];
  PASS([blur.button state] == NSOnState, "an effect is switched on");
  tick(@"effect.1.blur", NO);
  letItFollow();
  PASS(!clip.effects[1].enabled && clip.effects[0].enabled,
       "it can be switched off");
  PASS([inspector rowNamed: @"effect.1.blur.radius"].field != nil
       && [clip.effects[1].params count] > 0, "and keeps its numbers");
  [document.commandStack undo];
  PASS(clip.effects[1].enabled, "which can be undone");
  letItFollow();

  [[inspector rowNamed: @"effect.1.blur"].downButton performClick: nil];
  letItFollow();
  order = @[ @"grade", @"crop", @"blur" ];
  PASS_EQUAL(effectIDs(clip), order, "an effect can be moved down");
  PASS(![[inspector rowNamed: @"effect.2.blur"].downButton isEnabled]
       && [[inspector rowNamed: @"effect.2.blur"].upButton isEnabled],
       "the last one only up");
  [[inspector rowNamed: @"effect.2.blur"].upButton performClick: nil];
  letItFollow();
  [[inspector rowNamed: @"effect.1.blur"].upButton performClick: nil];
  letItFollow();
  order = @[ @"blur", @"grade", @"crop" ];
  PASS_EQUAL(effectIDs(clip), order, "and up again");
  PASS(![[inspector rowNamed: @"effect.0.blur"].upButton isEnabled],
       "where the first one cannot go further");
  [[inspector rowNamed: @"effect.0.blur"].removeButton performClick: nil];
  letItFollow();
  order = @[ @"grade", @"crop" ];
  PASS_EQUAL(effectIDs(clip), order, "Remove takes one off");
  while ([document.commandStack canUndo])
    [document.commandStack undo];
  letItFollow();
}

/* Every number of every sound effect is there, is called what the model calls
 * it, and changes itself and nothing else. */
static void testAudioEffects(VideoDocument *document, VEClip *clip)
{
  for (NSInteger type = VEAudioEffectTypeEQ;
       type <= VEAudioEffectTypeNormalize; type++)
    {
      NSMenuItem *item = [[[NSMenuItem alloc] init] autorelease];
      [item setTag: type];
      selectClips(document, @[ clip ]);
      [inspector addAudioEffectOfType: item];
      letItFollow();
      for (NSString *name in [VEAudioEffect parameterNamesForType: type])
        {
          NSString *row = [NSString stringWithFormat: @"sound-effect.0.%ld.%@",
                                    (long)type, name];
          NSMutableDictionary *expected = [NSMutableDictionary
            dictionaryWithDictionary: [clip.audioEffects[0] params]];
          drag(row, [[inspector rowNamed: row].slider maxValue]);
          letItFollow();
          NSDictionary *now = [clip.audioEffects[0] params];
          PASS([now[name] doubleValue] != [expected[name] doubleValue],
               "%s of sound effect %ld can be set (%s)", [name UTF8String],
               (long)type, [[now description] UTF8String]);
          expected[name] = now[name];
          PASS_EQUAL(now, expected, "and nothing else changes with it");
          PASS([[inspector rowNamed: row].label hasPrefix:
                 [VEAudioEffect labelForParameter: name ofType: type]],
               "and it goes by its name");
        }
      while ([document.commandStack canUndo])
        [document.commandStack undo];
      letItFollow();
    }
}

static void testKeyframes(VideoDocument *document, VEClip *clip)
{
  [clip.opacityKeyframes setValue: 0.0 atTime: 0.0];
  [clip.opacityKeyframes setValue: 1.0 atTime: 1.0];
  selectClips(document, @[ clip ]);
  [inspector setSection: @"picture.more" open: YES];
  choose(@"picture.style", @"Smooth");
  PASS([clip.opacityKeyframes styleAtTime: 0.0] == VEKeyframeStyleSmooth,
       "how keyed values travel is chosen for the whole clip");
  [document.commandStack undo];
  PASS([clip.opacityKeyframes styleAtTime: 0.0] == VEKeyframeStyleLinear,
       "and can be undone");
  [clip.opacityKeyframes removeValueAtTime: 0.0];
  [clip.opacityKeyframes removeValueAtTime: 1.0];
  letItFollow();

  /* Keyframes are set at the playhead. */
  TimelineController *timeline = document.timelineController;
  NSButton *box = [inspector rowNamed: @"opacityKeyframes"].button;
  [timeline movePlayheadTo: clip.timelineEnd + 1.0];
  letItFollow();
  PASS(![box isEnabled] && [[box toolTip] rangeOfString: @"playhead"].location
         != NSNotFound,
       "beside the clip no keyframe can be set, and the reason is given");
  [timeline movePlayheadTo: clip.timelineStart + 1.0];
  letItFollow();
  PASS([box isEnabled], "inside the clip it can");
  [clip.opacityKeyframes setValue: 0.0 atTime: 0.5];
  [clip.opacityKeyframes setValue: 1.0 atTime: 2.0];
  [clip.scaleKeyframes setValue: 1.0 atTime: 0.0];
  PASS([[clip keyframeTimes] count] == 2,
       "a size for the whole clip is no keyframe");
  [clip.scaleKeyframes removeValueAtTime: 0.0];
  [timeline goToKeyframeInDirection: 1];
  PASS(fabs([timeline playheadTime] - clip.timelineStart - 2.0) < 1.0e-6,
       "the playhead goes to the next keyframe");
  PASS([timeline keyframeInDirection: 1] == nil, "after which there is none");
  [timeline goToKeyframeInDirection: -1];
  PASS(fabs([timeline playheadTime] - clip.timelineStart - 0.5) < 1.0e-6,
       "and back to the one before");
  [timeline removeKeyframeAtPlayhead];
  PASS([[clip keyframeTimes] isEqual: @[ @2.0 ]], "which can be removed");
  [document.commandStack undo];
  PASS([[clip keyframeTimes] count] == 2, "and comes back with Undo");
  [clip.opacityKeyframes removeValueAtTime: 0.5];
  [clip.opacityKeyframes removeValueAtTime: 2.0];
  letItFollow();
}

static NSString *noteInClipSection(void)
{
  for (VEInspectorSection *section in [inspector sections])
    if ([section.identifier isEqualToString: @"clip"])
      for (VEInspectorRow *row in section.rows)
        if (row.kind == VEInspectorRowNote
            && ![row.identifier isEqualToString: @"clip.name"])
          return row.label;
  return nil;
}

/* The film plays a transition only as long as the clips have room. */
static void testShortTransition(VideoDocument *document, VEClip *clip)
{
  VETimeline *timeline = document.project.timeline;
  double end = clip.sourceOut;
  clip.sourceOut = 2.0;
  clip.transitionOut = [[VETransitionModel
    transitionWithID: VETransitionDissolve durationSeconds: 0.5] autorelease];
  [timeline packMainTrack];
  selectClips(document, @[ clip ]);
  PASS(noteInClipSection() == nil, "a transition that fits needs no word");
  type(@"transition-out.length", @"3");
  letItFollow();
  NSString *note = noteInClipSection();
  PASS(note != nil && [note rangeOfString: @"1.00 s"].location != NSNotFound
       && [note rangeOfString: @"3.00 s"].location != NSNotFound,
       "under one that does not stands how long it plays (%s)",
       [note UTF8String]);
  type(@"transition-out.length", @"0.5");
  letItFollow();
  PASS(noteInClipSection() == nil, "until it fits again");
  while ([document.commandStack canUndo])
    [document.commandStack undo];
  clip.transitionOut = nil;
  clip.sourceOut = end;
  [timeline packMainTrack];
  letItFollow();
}

static void testSeveral(VideoDocument *document, VEClip *first,
                        VEClip *second)
{
  first.volume = 0.25;
  second.volume = 0.75;
  selectClips(document, @[ first, second ]);
  PASS([inspector rowNamed: @"start"] == nil,
       "several clips have no common start");
  PASS_EQUAL([[inspector rowNamed: @"volume"].field stringValue], @"Mixed",
             "what differs between them is called mixed");
  PASS_EQUAL([[inspector rowNamed: @"opacity"].field stringValue], @"100 %",
             "what does not is shown");
  type(@"volume", @"50");
  letItFollow();
  PASS(first.volume == 0.5 && second.volume == 0.5,
       "a number typed goes to all of them");
  PASS_EQUAL([[inspector rowNamed: @"volume"].field stringValue], @"50 %",
             "and is common from then on");
  [document.commandStack undo];
  PASS(first.volume == 0.25 && second.volume == 0.75,
       "one step gives each its own back");
  first.volume = second.volume = 1.0;

  /* The media lasts 20 seconds. */
  NSArray *lengths = @[ @(first.sourceOut), @(second.sourceOut) ];
  second.sourceIn = 1.0;
  second.sourceOut = 4.0;
  letItFollow();
  type(@"duration", @"00:00:30:00");
  letItFollow();
  PASS(first.sourceOut == 20.0 && second.sourceOut == 20.0,
       "a duration for several ends with the media of each (%g, %g)",
       first.sourceOut, second.sourceOut);
  [document.commandStack undo];
  selectClips(document, @[ first, second ]);
  type(@"duration", @"00:00:00:01");
  letItFollow();
  PASS(second.sourceOut == 4.0, "a clip that is hardly there is refused");
  second.sourceIn = 0.0;
  first.sourceOut = [lengths[0] doubleValue];
  second.sourceOut = [lengths[1] doubleValue];
  [document.project.timeline packMainTrack];

  VEClip *music = addClip(document, VETrackKindMusic, 2.0);
  music.timelineStart = 20.0;
  selectClips(document, @[ first, music ]);
  PASS(shows(@"sound") && !shows(@"picture"),
       "clips of different kinds show what they share");
}

static void testProject(VideoDocument *document)
{
  selectClips(document, @[]);
  PASS(shows(@"project") && !shows(@"clip"),
       "without a selection the project's settings show");
  VEInspectorRow *first = [[inspector sections][0].rows firstObject];
  PASS(first.kind == VEInspectorRowNote && [first.label length] > 0,
       "after a sentence that says what to do");
  PASS(![inspector isSectionOpen: @"storage"]
       && [inspector rowNamed: @"storage.thumbnails"].button == nil,
       "clearing caches is out of the way");
  NSPopUpButton *proxies = [inspector rowNamed: @"project.proxies"].popup;
  PASS([proxies numberOfItems] == 3,
       "the project settings offer automatic, never and ask");
  [proxies selectItemAtIndex: 1];
  [proxies sendAction: [proxies action] to: [proxies target]];
  PASS(document.project.settings.proxyMode == VEProxyModeNever
       && [document isDocumentEdited],
       "choosing one changes the project, which is something to save");
  [document.commandStack undo];
  PASS(document.project.settings.proxyMode != VEProxyModeNever,
       "and to undo");
  letItFollow();
}

/* The size of the viewer's picture, once it is upright or not. */
static NSSize pictureOnceUpright(VideoDocument *document, BOOL upright)
{
  NSSize shown = NSZeroSize;
  for (int i = 0; i < 200; i++)
    {
      shown = [[document.engine renderFrameAtTime: 0.0] size];
      if ((shown.height > shown.width) == upright)
        break;
      letItFollow();
    }
  return shown;
}

/* The film's frame and rate, and what clips of another shape do in it. */
static void testFormat(VideoDocument *document, VEClip *clip)
{
  VEProjectSettings *settings = document.project.settings;
  VEMediaAsset *asset = [document.project assetWithID: @"asset"];
  asset.width = 1441;
  asset.height = 1080;
  asset.framesPerSecond = 30000.0 / 1001.0;
  settings.width = 1920;
  settings.height = 1080;
  settings.fps = 29.97;
  selectClips(document, @[]);
  PASS_EQUAL([[inspector rowNamed: @"project.frame-size"].popup
               titleOfSelectedItem], @"1920 x 1080 (Full HD)",
             "the project page says how large the film is");
  PASS_EQUAL([[inspector rowNamed: @"project.frame-rate"].popup
               titleOfSelectedItem], @"29.97 fps", "and how fast");
  choose(@"project.frame-size", @"1080 x 1920 (Vertical)");
  letItFollow();
  PASS(settings.width == 1080 && settings.height == 1920
       && settings.fps == 29.97, "it can be made upright");
  PASS_EQUAL([document.commandStack topUndoCommandName], @"Frame Size",
             "which is one step");
  NSSize shown = pictureOnceUpright(document, YES);
  PASS(shown.height > shown.width, "the viewer follows (%g x %g)",
       shown.width, shown.height);
  [document.mainWindowController handleUndo: nil];
  letItFollow();
  PASS(settings.width == 1920 && settings.height == 1080, "and is undone");
  shown = pictureOnceUpright(document, NO);
  PASS(shown.width > shown.height, "in the viewer, too");

  choose(@"project.frame-size", @"Same as First Clip (1440 x 1080)");
  letItFollow();
  PASS(settings.width == 1440 && settings.height == 1080,
       "the first clip can say how large, in even numbers");
  PASS_EQUAL([[inspector rowNamed: @"project.frame-size"].popup
               titleOfSelectedItem], @"1440 x 1080 (Custom)",
             "a size without a name shows its numbers");
  NSUInteger steps = [[document.commandStack topUndoCommandName] length];
  choose(@"project.frame-size", @"Same as First Clip (1440 x 1080)");
  PASS(steps > 0 && settings.width == 1440
       && [[inspector rowNamed: @"project.frame-size"].popup
            indexOfSelectedItem] == 5, "choosing it again changes nothing");
  choose(@"project.frame-rate", @"50 fps");
  letItFollow();
  PASS(settings.fps == 50.0, "so can the frame rate");
  choose(@"project.frame-rate", @"Same as First Clip (29.97 fps)");
  letItFollow();
  PASS(fabs(settings.fps - 29.97) < 0.001, "and be that of the clip");
  for (int i = 0; i < 3; i++)
    [document.mainWindowController handleUndo: nil];
  letItFollow();
  PASS(settings.width == 1920 && settings.fps == 29.97, "all to undo");

  selectClips(document, @[ clip ]);
  choose(@"conform", @"Fill (Crop)");
  letItFollow();
  PASS(clip.fillsFrame, "a clip of another shape can fill the frame");
  [document.mainWindowController handleUndo: nil];
  letItFollow();
  PASS(!clip.fillsFrame && [[inspector rowNamed: @"conform"].popup
                              indexOfSelectedItem] == 0, "or not");
  clip.autoMotionPreset = VEAutoMotionPresetPanLeft;
  selectClips(document, @[ clip ]);
  PASS(![inspector rowNamed: @"conform"].popup.isEnabled
       && [[inspector rowNamed: @"conform"].popup indexOfSelectedItem] == 1,
       "with a motion it always does");
  clip.autoMotionPreset = VEAutoMotionPresetNone;
  asset.width = 1920;
  selectClips(document, @[]);
  selectClips(document, @[ clip ]);
  PASS([inspector rowNamed: @"conform"] == nil,
       "a clip with the shape of the film has no such choice");
}

static void testFrameSizeDialog(void)
{
  VEFrameSizeDialog *dialog = [[[VEFrameSizeDialog alloc]
    initWithSize: NSMakeSize(1920.0, 1080.0)] autorelease];
  void (^enter)(NSString *, NSString *) = ^(NSString *w, NSString *h) {
    [dialog.widthField setStringValue: w];
    [dialog.heightField setStringValue: h];
    [dialog controlTextDidChange: nil];
  };
  enter(@"1000", @"500");
  PASS([dialog.okButton isEnabled]
       && NSEqualSizes(dialog.size, NSMakeSize(1000.0, 500.0)),
       "any size can be typed");
  enter(@"1001", @"500");
  PASS(![dialog.okButton isEnabled], "but not an odd one");
  enter(@"10", @"500");
  PASS(![dialog.okButton isEnabled], "nor a tiny one");
  enter(@"", @"500");
  PASS(![dialog.okButton isEnabled]
       && NSEqualSizes(dialog.size, NSMakeSize(1000.0, 500.0)), "nor none");
}

static NSEvent *wheel(NSWindow *window)
{
  return [NSEvent mouseEventWithType: NSScrollWheel
                            location: NSMakePoint(5.0, 5.0)
                       modifierFlags: 0
                           timestamp: 0
                        windowNumber: [window windowNumber]
                             context: [window graphicsContext]
                         eventNumber: 0
                          clickCount: 0
                            pressure: 0.0
                        buttonNumber: 0
                              deltaX: 0.0
                              deltaY: -1.0
                              deltaZ: 0.0];
}

/* A single click, already over when the field waits for its end. */
static void click(NSView *view)
{
  NSWindow *window = [view window];
  NSPoint middle = [view convertPoint: NSMakePoint(NSMaxX([view bounds]) - 10.0,
                                                   NSMidY([view bounds]))
                               toView: nil];
  NSEvent *events[2];
  for (int i = 0; i < 2; i++)
    events[i] = [NSEvent mouseEventWithType: i == 0 ? NSLeftMouseDown
                                                    : NSLeftMouseUp
                                   location: middle
                              modifierFlags: 0
                                  timestamp: 0
                               windowNumber: [window windowNumber]
                                    context: [window graphicsContext]
                                eventNumber: 0
                                 clickCount: 1
                                   pressure: 0];
  [NSApp postEvent: events[1] atStart: NO];
  [window sendEvent: events[0]];
}

static id focus(NSWindow *window)
{
  id first = [window firstResponder];
  return [first isKindOfClass: [NSTextView class]] ? [first delegate] : first;
}

static void testKeyboard(VideoDocument *document, NSWindow *window,
                         VEClip *clip)
{
  selectClips(document, @[ clip ]);
  letItFollow();
  [window makeFirstResponder: [inspector rowNamed: @"speed"].popup];
  NSPoint top = [[(NSScrollView *)[inspector panel] contentView] bounds].origin;
  NSUInteger steps = 0;
  BOOL seen = YES;
  while (steps++ < 60 && focus(window) != [inspector rowNamed: @"volume"].field)
    {
      [NSApp sendEvent: [NSEvent keyEventWithType: NSKeyDown
          location: NSZeroPoint modifierFlags: 0 timestamp: 0
          windowNumber: [window windowNumber]
          context: [window graphicsContext] characters: @"\t"
          charactersIgnoringModifiers: @"\t" isARepeat: NO keyCode: 23]];
      seen = seen && [focus(window) isKindOfClass: [NSControl class]]
        && NSHeight([focus(window) visibleRect])
           >= NSHeight([focus(window) bounds]);
    }
  PASS(steps < 60, "Tab goes from row to row");
  PASS(seen && !NSEqualPoints(top,
         [[(NSScrollView *)[inspector panel] contentView] bounds].origin),
       "and scrolls to where it is");

  [inspector addEffectWithID: @"grade"];
  [inspector addEffectWithID: @"blur"];
  letItFollow();
  [window makeFirstResponder: [inspector rowNamed: @"effect.1.blur"].upButton];
  [[inspector rowNamed: @"effect.1.blur"].upButton performClick: nil];
  letItFollow();
  PASS(focus(window) == [inspector rowNamed: @"effect.0.blur"].button,
       "the keyboard stays with an effect that was moved");
  while ([document.commandStack canUndo])
    [document.commandStack undo];
}

static void testLayout(VideoDocument *document, NSArray *clips)
{
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(100, 100, 320, 400)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered defer: NO];
  NSScrollView *panel = (NSScrollView *)[inspector panel];
  [[window contentView] addSubview: panel];
  [window orderFront: nil];

  selectClips(document, @[ clips[0] ]);
  NSTextField *number = [inspector rowNamed: @"speed"].field;
  click(number);
  PASS(NSEqualRanges([[number currentEditor] selectedRange],
                     NSMakeRange(0, [[number stringValue] length])),
       "a click into a number selects it, so that typing replaces it (%s)",
       [NSStringFromRange([[number currentEditor] selectedRange]) UTF8String]);
  click(number);
  PASS([[number currentEditor] selectedRange].length == 0,
       "and the next one sets the insertion point");
  [window makeFirstResponder: nil];
  NSArray *selections = @[ @[], @[ clips[0] ], @[ clips[1] ], @[ clips[2] ],
                           @[ clips[0], clips[1] ] ];
  /* The pane is 308.182 wide at a scale of 1.1. */
  for (NSNumber *width in @[ @320.0, @308.182 ])
    for (NSArray *selection in selections)
      {
        [panel setFrameSize: NSMakeSize([width doubleValue], 400.0)];
        selectClips(document, selection);
        openEverything();
        if ([selection count] > 0)
          {
            NSMenuItem *longest = [[[NSMenuItem alloc] init] autorelease];
            [longest setTag: VEAudioEffectTypeNormalize];
            [inspector addEffectWithID: @"grade"];
            [inspector addAudioEffectOfType: longest];
            letItFollow();
          }
        checkRows([NSString stringWithFormat: @"%lu clips of kind %lu at %@",
          (unsigned long)[selection count],
          (unsigned long)[selections indexOfObjectIdenticalTo: selection],
          width]);
        while ([document.commandStack canUndo])
          [document.commandStack undo];
      }

  /* The wheel only ever scrolls. */
  selectClips(document, @[ clips[0] ]);
  letItFollow();
  double volume = ((VEClip *)clips[0]).volume;
  [[panel contentView] scrollToPoint: NSMakePoint(0.0, 200.0)];
  for (NSString *name in @[ @"opacity", @"volume", @"label" ])
    {
      double before = [[panel contentView] bounds].origin.y;
      VEInspectorRow *row = [inspector rowNamed: name];
      NSControl *control = row.slider != nil ? row.slider : row.popup;
      [control scrollWheel: wheel(window)];
      PASS([[panel contentView] bounds].origin.y != before,
           "the wheel scrolls also over %s", [name UTF8String]);
    }
  PASS(((VEClip *)clips[0]).volume == volume
       && ![document.commandStack canUndo], "and changes nothing");

  testKeyboard(document, window, clips[0]);
  [panel removeFromSuperview];
  [window release];
}

/* The selection is kept, however the caller holds it. */
static void testOwnership(VideoDocument *document, VEClip *first,
                          VEClip *second)
{
  extern BOOL NSZombieEnabled;
  BOOL zombies = NSZombieEnabled;
  NSZombieEnabled = YES;
  NSAutoreleasePool *inner = [NSAutoreleasePool new];
  [inspector showForClips: [NSMutableArray arrayWithObjects: first, second,
                                           nil]];
  [inner release];
  PASS_RUNS(type(@"volume", @"40"),
            "the selection outlives the list it was shown with");
  PASS(first.volume == 0.4 && second.volume == 0.4, "and is still edited");
  [document.commandStack undo];

  VEClip *gone = [VEClip clipWithAssetID: @"asset"];
  gone.sourceOut = 1.0;
  [inspector showForClip: gone];
  [gone release];
  PASS_RUNS([inspector showForClip: first],
            "a clip that is shown is kept as long as it is shown");
  [inspector showForClips: @[ first, second ]];
  drag(@"volume", 30.0);
  [inspector setDocument: nil];
  PASS([[inspector shownClips] count] == 0,
       "an inspector without a document lets go of the clips");
  PASS_RUNS(letItFollow(), "and forgets what it was about to do");
  NSZombieEnabled = zombies;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [VEApplication sharedApplication];
  [[NSUserDefaults standardUserDefaults] removeObjectForKey: kOpenSections];

  VideoDocument *document = [VideoDocument new];
  NSString *records = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-inspector-%d", (int)getpid()]];
  VERecoveryStore *store =
    [[VERecoveryStore alloc] initWithDirectory: records];
  document.recoveryStore = store;
  [document makeWindowControllers];
  [store release];
  inspector = [InspectorController new];
  PASS(!shows(@"project"), "no project settings without a document");
  inspector.document = document;
  PASS(shows(@"project"),
       "project settings show as soon as the inspector has its document");

  PASS_RUNS([inspector release],
            "an inspector is released without a crash");
  /* From here on the one in the window. */
  inspector = document.inspectorController;

  addAsset(document, @"asset", VEMediaTypeVideo);
  addAsset(document, @"music", VEMediaTypeAudio);
  VEClip *clip = addClip(document, VETrackKindMain, 2.0);
  VEClip *second = addClip(document, VETrackKindMain, 8.0);
  selectClips(document, @[ clip ]);
  PASS(shows(@"clip") && !shows(@"project"), "a selected clip replaces them");

  testSections(document, clip);
  testTyping(document, clip);
  testPlacing(document);
  testFades(document, clip);
  testEffects(document, clip);
  testOrderOfEffects(document, clip);
  testAudioEffects(document, clip);
  testKeyframes(document, clip);
  testShortTransition(document, clip);
  testSeveral(document, clip, second);
  testProject(document);
  testFormat(document, clip);
  testFrameSizeDialog();

  VEClip *title = [[VEClip titleClipWithText: @"Hello" durationSeconds: 3.0]
                    autorelease];
  [[document.project.timeline trackForKind: VETrackKindTitles]
    addClip: title];
  selectClips(document, @[ title ]);
  PASS_EQUAL([inspector sections][0].identifier, @"title",
             "a title's text comes first");
  NSPopUpButton *motion = [inspector rowNamed: @"motion"].popup;
  PASS_EQUAL([motion titleOfSelectedItem], @"None",
             "a title that stands still has no motion");
  NSDictionary *standing = [[title.titlePayload retain] autorelease];
  NSMutableDictionary *rolling =
    [NSMutableDictionary dictionaryWithDictionary: standing];
  rolling[VETitleTextKey] = @"Ada\nGrace";
  rolling[VETitleAnimationDurationKey] = @5.0;
  title.titlePayload = rolling;
  selectClips(document, @[ title ]);
  PASS_EQUAL([[inspector rowNamed: @"motion"].popup titleOfSelectedItem],
             @"Roll", "credits that roll say so here too");
  title.titlePayload = standing;
  selectClips(document, @[ title ]);
  VEClip *overlay =
    [[document.project.timeline trackForKind: VETrackKindOverlay].clips
      firstObject];
  [document.commandStack removeAllCommands];
  testLayout(document, @[ clip, overlay, title ]);
  testOwnership(document, clip, second);

  [document close];
  PASS_RUNS([document release],
            "a closed document tears its engine down without raising");
  [[NSUserDefaults standardUserDefaults] removeObjectForKey: kOpenSections];
  [[NSFileManager defaultManager] removeItemAtPath: records error: NULL];
  [arp release];
  return 0;
}
