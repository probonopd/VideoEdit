/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClipMenu.h"
#import "VETrack.h"
#import "MainWindowController+Clips.h"
#import "VEEffectCatalog.h"
#import "VEMenuChoices.h"
#import "VETransitionModel.h"

/* Keys of an entry. An entry without a title is a separator. */
static NSString * const kTitle = @"title";
static NSString * const kAction = @"action";
static NSString * const kTag = @"tag";
static NSString * const kObject = @"object";
static NSString * const kKey = @"key";
static NSString * const kShift = @"shift";
static NSString * const kItems = @"items";
static NSString * const kLabelColors = @"label-colors";
/* In the short form too. */
static NSString * const kShort = @"short";
static NSString * const kOnlyShort = @"only-short";

static NSDictionary *Item(NSString *title, SEL action)
{
  return @{ kTitle: title, kAction: NSStringFromSelector(action) };
}

static NSDictionary *Tagged(NSString *title, SEL action, NSInteger tag)
{
  return @{ kTitle: title, kAction: NSStringFromSelector(action),
            kTag: @(tag) };
}

static NSDictionary *With(NSDictionary *entry, NSDictionary *more)
{
  NSMutableDictionary *result =
    [NSMutableDictionary dictionaryWithDictionary: entry];
  [result addEntriesFromDictionary: more];
  return result;
}

static NSDictionary *Short(NSDictionary *entry)
{
  return With(entry, @{ kShort: @YES });
}

/* The menu bar has these under Edit. */
static NSDictionary *OnlyShort(NSDictionary *entry)
{
  return With(Short(entry), @{ kOnlyShort: @YES });
}

@implementation VEClipMenu

/* The tag is the speed in hundredths. */
+ (NSArray<NSDictionary *> *)speedEntries
{
  return @[
    Tagged(_(@"Slow 0.25x"), @selector(setClipSpeed:), 25),
    Tagged(_(@"Slow 0.5x"), @selector(setClipSpeed:), 50),
    Tagged(_(@"Normal"), @selector(setClipSpeed:), 100),
    Tagged(_(@"Fast 2x"), @selector(setClipSpeed:), 200),
    Tagged(_(@"Fast 4x"), @selector(setClipSpeed:), 400),
    Tagged(_(@"Fast 8x"), @selector(setClipSpeed:), 800),
    With(Item(_(@"Custom..."), @selector(showSpeedDialog:)), @{ kKey: @"j" }),
    @{},
    Item(_(@"Reverse"), @selector(toggleClipReversed:)),
    Item(_(@"Keep Pitch"), @selector(toggleClipKeepsPitch:))
  ];
}

/* The tag is the volume in percent. */
+ (NSArray<NSDictionary *> *)volumeEntries
{
  return @[
    Item(_(@"Mute"), @selector(toggleClipMuted:)),
    @{},
    Tagged(_(@"Quiet 25%"), @selector(setClipVolume:), 25),
    Tagged(_(@"Quiet 50%"), @selector(setClipVolume:), 50),
    Tagged(_(@"Normal 100%"), @selector(setClipVolume:), 100),
    Tagged(_(@"Loud 150%"), @selector(setClipVolume:), 150),
    Tagged(_(@"Loud 200%"), @selector(setClipVolume:), 200),
    @{},
    Item(_(@"Audio Fade In"), @selector(toggleClipFadeIn:)),
    Item(_(@"Audio Fade Out"), @selector(toggleClipFadeOut:)),
    @{},
    Item(_(@"Enhance Voice"), @selector(toggleClipVoiceEnhanced:)),
    Item(_(@"Normalize Loudness"), @selector(toggleClipNormalized:)),
    @{},
    Item(_(@"Reset Volume"), @selector(resetClipVolume:))
  ];
}

/* The tag of a rotation is in degrees, clockwise. */
+ (NSArray<NSDictionary *> *)rotationEntries
{
  return @[
    Tagged(_(@"Rotate Right"), @selector(rotateClip:), 90),
    Tagged(_(@"Rotate Left"), @selector(rotateClip:), -90),
    @{},
    Tagged(_(@"Flip Horizontally"), @selector(flipClip:), VEClipFlipHorizontal),
    Tagged(_(@"Flip Vertically"), @selector(flipClip:), VEClipFlipVertical),
    @{},
    Item(_(@"Reset Rotation"), @selector(resetClipRotation:))
  ];
}

/* The tag is whether the picture fills the frame. */
+ (NSArray<NSDictionary *> *)conformEntries
{
  return @[
    Tagged(_(@"Fit"), @selector(setClipFillsFrame:), NO),
    Tagged(_(@"Fill (Crop)"), @selector(setClipFillsFrame:), YES)
  ];
}

/* Opacity has its row in the inspector, the click highlights are in the
 * Screen Recording menu, and a LUT, which asks for a file, is among the
 * commands at the end. */
+ (NSArray<NSString *> *)effectsFoundElsewhere
{
  return @[ @"opacity", @"clicks", @"lut" ];
}

/* One submenu for each category that has something in it: single effects,
 * by their ID, then the ready-made looks, by theirs. */
+ (NSArray<NSDictionary *> *)effectEntries
{
  NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
  for (NSNumber *category in @[ @(VEEffectCategoryColor),
                                @(VEEffectCategoryLook),
                                @(VEEffectCategoryBlur),
                                @(VEEffectCategorySharpen),
                                @(VEEffectCategoryTransform),
                                @(VEEffectCategoryDistort),
                                @(VEEffectCategoryOther) ])
    {
      VEEffectCategory which = [category integerValue];
      NSMutableArray<NSDictionary *> *items = [NSMutableArray array];
      for (VEEffectDefinition *effect in
             [VEEffectCatalog effectsInCategory: which])
        {
          if ([[self effectsFoundElsewhere] containsObject: effect.effectID])
            continue;
          NSString *title = _(effect.label);
          [items addObject: With(Item(title, @selector(toggleClipEffect:)),
                                 @{ kObject: effect.effectID })];
        }
      NSArray<VEEffectPreset *> *looks =
        [VEEffectCatalog presetsInCategory: which];
      if ([items count] > 0 && [looks count] > 0)
        [items addObject: @{}];
      for (VEEffectPreset *look in looks)
        [items addObject: With(Item(_(look.label), @selector(applyClipLook:)),
                               @{ kObject: look.presetID })];
      if ([items count] > 0)
        [entries addObject: @{ kTitle: _(VEEffectCategoryDisplayName(which)),
                               kItems: items }];
    }
  [entries addObject: @{}];
  [entries addObject: Item(_(@"Match Color to Previous Clip"),
                           @selector(matchColor:))];
  [entries addObject: Item(_(@"White Balance..."),
                           @selector(setWhiteBalance:))];
  [entries addObject: With(Item(_(@"Load LUT..."),
                                @selector(toggleClipEffect:)),
                           @{ kObject: @"lut" })];
  [entries addObject: @{}];
  [entries addObject: Item(_(@"Remove All Effects"),
                           @selector(removeClipEffects:))];
  return entries;
}

+ (NSArray<NSDictionary *> *)transitionEntries
{
  return @[
    With(Item(_(@"Add Transition..."), @selector(addTransition:)),
         @{ kKey: @"t" }),
    @{},
    Tagged(_(@"Transition In..."), @selector(chooseClipTransition:),
           VETransitionEdgeIn),
    Tagged(_(@"Transition Out..."), @selector(chooseClipTransition:),
           VETransitionEdgeOut),
    @{},
    Item(_(@"Video Fade In"), @selector(toggleClipPictureFadeIn:)),
    Item(_(@"Video Fade Out"), @selector(toggleClipPictureFadeOut:)),
    @{},
    Item(_(@"Remove Transitions"), @selector(removeClipTransitions:))
  ];
}

+ (NSArray<NSDictionary *> *)keyframeEntries
{
  return @[
    Item(_(@"Previous Keyframe"), @selector(goToPreviousKeyframe:)),
    Item(_(@"Next Keyframe"), @selector(goToNextKeyframe:)),
    @{},
    Item(_(@"Remove Keyframe"), @selector(removeKeyframe:))
  ];
}

/* What makes software that was filmed easier to follow. */
+ (NSArray<NSDictionary *> *)recordingEntries
{
  return @[
    Item(_(@"Zoom to Area..."), @selector(zoomToArea:)),
    Item(_(@"Zoom to Clicks..."), @selector(zoomToClicks:)),
    Item(_(@"Remove Zoom"), @selector(removeZoom:)),
    @{},
    Item(_(@"Hide Area..."), @selector(hideArea:)),
    Item(_(@"Hide Area from Playhead..."), @selector(hideAreaFromPlayhead:)),
    @{},
    With(Item(_(@"Click Highlights..."), @selector(toggleClipEffect:)),
         @{ kObject: @"clicks" }),
    Item(_(@"Shorten Waiting..."), @selector(shortenWaiting:)),
    Item(_(@"Add Keystroke Captions"), @selector(addKeystrokeCaptions:))
  ];
}

+ (NSArray<NSDictionary *> *)entries
{
  return @[
    With(Short(Item(_(@"Split at Playhead"), @selector(splitAtPlayhead:))),
         @{ kKey: @"b" }),
    Item(_(@"Trim Start to Playhead"), @selector(trimStartToPlayhead:)),
    Item(_(@"Trim End to Playhead"), @selector(trimEndToPlayhead:)),
    Item(_(@"Nudge Left"), @selector(nudgeLeft:)),
    Item(_(@"Nudge Right"), @selector(nudgeRight:)),
    Short(@{}),
    Short(@{ kTitle: _(@"Speed"), kItems: [self speedEntries] }),
    Short(Item(_(@"Add Freeze Frame"), @selector(addFreezeFrame:))),
    Short(@{ kTitle: _(@"Volume"), kItems: [self volumeEntries] }),
    Short(@{ kTitle: _(@"Rotate and Flip"), kItems: [self rotationEntries] }),
    Short(@{ kTitle: _(@"Spatial Conform"), kItems: [self conformEntries] }),
    Short(@{ kTitle: _(@"Effects"), kItems: [self effectEntries] }),
    Short(@{ kTitle: _(@"Transition"), kItems: [self transitionEntries] }),
    Short(@{ kTitle: _(@"Keyframes"), kItems: [self keyframeEntries] }),
    Short(@{ kTitle: _(@"Screen Recording"),
             kItems: [self recordingEntries] }),
    Short(@{}),
    Short(Item(_(@"Edit Title..."), @selector(editClipTitle:))),
    With(Short(Item(_(@"Replace Media..."), @selector(replaceMedia:))),
         @{ kKey: @"r" }),
    Short(Item(_(@"Locate Missing Media..."), @selector(locateMissingMedia:))),
    Short(Item(_(@"Duration..."), @selector(showDurationDialog:))),
    Item(_(@"Match Durations"), @selector(matchDurations:)),
    Short(Item(_(@"End with Film"), @selector(endClipsWithFilm:))),
    Short(@{ kTitle: _(@"Label Color"), kLabelColors: @YES }),
    Short(@{}),
    OnlyShort(Item(_(@"Copy"), @selector(copy:))),
    OnlyShort(Item(_(@"Paste at Playhead"), @selector(paste:))),
    OnlyShort(Item(_(@"Duplicate"), @selector(duplicateSelected:))),
    OnlyShort(Item(_(@"Delete"), @selector(deleteSelected:))),
    With(Short(Item(_(@"Ripple Delete"), @selector(rippleDeleteSelected:))),
         @{ kKey: @"\b", kShift: @YES }),
    Short(@{}),
    Short(Item(_(@"Show in Inspector"), @selector(showClipInInspector:)))
  ];
}

+ (void)addEntries:(NSArray<NSDictionary *> *)entries
            toMenu:(NSMenu *)menu
            target:(id)target
          withKeys:(BOOL)withKeys
{
  for (NSDictionary *entry in entries)
    {
      if (entry[kTitle] == nil)
        {
          [menu addItem: [NSMenuItem separatorItem]];
          continue;
        }
      NSMenuItem *item = [[NSMenuItem alloc]
        initWithTitle: entry[kTitle]
               action: entry[kAction] != nil
                         ? NSSelectorFromString(entry[kAction]) : NULL
        keyEquivalent: (withKeys ? entry[kKey] : nil) ?: @""];
      if (withKeys && entry[kKey] != nil)
        [item setKeyEquivalentModifierMask: entry[kShift] != nil
           ? (NSEventModifierFlagCommand | NSEventModifierFlagShift)
           : NSEventModifierFlagCommand];
      [item setTag: [entry[kTag] integerValue]];
      [item setRepresentedObject: entry[kObject]];
      [item setTarget: target];
      if (entry[kItems] != nil || entry[kLabelColors] != nil)
        {
          NSMenu *submenu = [[NSMenu alloc] initWithTitle: entry[kTitle]];
          if (entry[kLabelColors] != nil)
            [VEMenuChoices addLabelColorsToMenu: submenu
                                         target: target
                                         action: @selector(setClipColorLabel:)];
          else
            [self addEntries: entry[kItems] toMenu: submenu target: target
                    withKeys: withKeys];
          [item setSubmenu: submenu];
          [submenu release];
        }
      [menu addItem: item];
      [item release];
    }
}

+ (void)addItemsToMenu:(NSMenu *)menu
{
  NSMutableArray<NSDictionary *> *shown = [NSMutableArray array];
  for (NSDictionary *entry in [self entries])
    {
      if (![entry[kOnlyShort] boolValue])
        {
          [shown addObject: entry];
        }
    }
  [self addEntries: shown toMenu: menu target: nil withKeys: YES];
}

/* A clip can be right-clicked in a window that is not the key one, so the
 * items name their target instead of asking the responder chain. */
+ (NSMenu *)contextMenuWithTarget:(id)target
{
  NSMutableArray<NSDictionary *> *shown = [NSMutableArray array];
  for (NSDictionary *entry in [self entries])
    if ([entry[kShort] boolValue])
      [shown addObject: entry];
  NSMenu *menu = [[NSMenu alloc] initWithTitle: @""];
  [self addEntries: shown toMenu: menu target: target withKeys: NO];
  return [menu autorelease];
}

/* The tag is the track kind; a video track is an overlay layer, as the
 * storyline stays the one main track. */
+ (NSArray<NSDictionary *> *)addTrackEntries
{
  return @[
    Tagged(_(@"Video Track"), @selector(addTrack:), VETrackKindOverlay),
    Tagged(_(@"Audio Track"), @selector(addTrack:), VETrackKindMusic),
    Tagged(_(@"Title Track"), @selector(addTrack:), VETrackKindTitles)
  ];
}

+ (void)addAddTrackItemsToMenu:(NSMenu *)menu
{
  [self addEntries: [self addTrackEntries] toMenu: menu target: nil
          withKeys: NO];
}

+ (NSMenu *)menuForTrack:(VETrack *)track
                   named:(NSString *)name
              withTarget:(id)target
{
  NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
  if (track.kind != VETrackKindTitles)
    {
      [entries addObject: Item(_(@"Mute Track"), @selector(toggleTrackMuted:))];
      [entries addObject: Item(_(@"Solo Track"),
                               @selector(toggleTrackSoloed:))];
    }
  if (track.mediaType == VETrackMediaTypeVideo)
    {
      [entries addObject: Item(_(@"Hide Track"),
                               @selector(toggleTrackHidden:))];
    }
  [entries addObjectsFromArray: @[
    @{},
    Item(_(@"Paste at Playhead"), @selector(paste:)),
    @{},
    @{ kTitle: _(@"Add Track"), kItems: [self addTrackEntries] },
    Item([NSString stringWithFormat: _(@"Remove Track %@"), name],
         @selector(removeCurrentTrack:))
  ]];
  NSMenu *menu = [[NSMenu alloc] initWithTitle: @""];
  [self addEntries: entries toMenu: menu target: target withKeys: NO];
  return [menu autorelease];
}

+ (NSMenu *)menuForPictureWithTarget:(id)target
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle: @""];
  [self addEntries: @[
          Item(_(@"Play/Pause"), @selector(toggleTimelinePlayback:)),
          @{},
          Item(_(@"Mark In"), @selector(markIn:)),
          Item(_(@"Mark Out"), @selector(markOut:)),
          Item(_(@"Add Marker"), @selector(addMarkerAtPlayhead:)),
          @{},
          Item(_(@"Enter Full Screen"), @selector(toggleFullScreen:)) ]
            toMenu: menu target: target withKeys: NO];
  return [menu autorelease];
}

+ (NSMenu *)speedMenuWithTarget:(id)target
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle: _(@"Speed")];
  [self addEntries: [self speedEntries] toMenu: menu target: target
          withKeys: NO];
  return [menu autorelease];
}

@end
