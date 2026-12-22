/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The effects of a clip: those of the picture, then those of the sound,
 * each under its name with everything that can be set, and the menus that
 * add more. */

#import "InspectorControllerPrivate.h"

#import "TimelineController+ClipSettings.h"
#import "VEAudioEffect.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"

/* How a number of an effect is written, and what it is multiplied by for
 * that. */
typedef struct
{
  NSString *format;
  double factor;
} VEInspectorUnit;

@interface InspectorController (EffectMenus)
- (BOOL)allClipsHaveEffect:(NSString *)effectID;
- (NSMenu *)pictureEffectsMenu;
- (NSMenu *)soundEffectsMenu;
- (void)popUpMenu:(NSMenu *)menu at:(NSView *)button;
- (NSString *)chooseEffectFile;
@end

@implementation InspectorController (EffectRows)

- (VEInspectorUnit)unitOfParameter:(VEEffectParameterSpec *)spec
                          ofEffect:(VEEffectDefinition *)effect
{
  VEInspectorUnit plain = { @"%.2f", 1.0 };
  VEInspectorUnit fraction = { @"%.0f %%", 100.0 };
  VEInspectorUnit percent = { @"%.0f %%", 1.0 };
  VEInspectorUnit pixels = { @"%.0f px", 1.0 };
  VEInspectorUnit kelvin = { @"%.0f K", 1.0 };
  NSString *name = effect.effectID;
  /* A plugin does not say what its numbers are. */
  if (effect.service != nil)
    return plain;
  if ([name isEqualToString: @"crop"])
    return percent;
  if ([name isEqualToString: @"resize"] || [name isEqualToString: @"blur"])
    return pixels;
  if ([name isEqualToString: @"temperature"])
    return kelvin;
  if ([name isEqualToString: @"exposure"] || [name isEqualToString: @"sharpen"])
    return plain;
  return fraction;
}

/* What a number of a built-in effect does, nil for one of a plugin. */
- (NSString *)explanationOfParameter:(NSString *)name
                            ofEffect:(NSString *)effectID
{
  if ([effectID isEqualToString: @"grade"])
    {
      NSString *band = [[name componentsSeparatedByString: @"-"] firstObject];
      return @{
        @"lift": _(@"Lift sets the level of the shadows. Raising one color tints the dark areas"),
        @"gamma": _(@"Gamma sets the level of the midtones and leaves black and white alone. Raising one color tints them"),
        @"gain": _(@"Gain sets the level of the highlights. Raising one color tints the bright areas")
      }[band];
    }
  return @{
    @"brightness": _(@"Makes the video brighter or darker as a whole. 100 percent changes nothing"),
    @"contrast": _(@"Sets how far bright and dark areas are apart. Use it when the video looks flat"),
    @"saturation": _(@"Sets how strong the colors are. 0 percent is black and white, 100 percent changes nothing"),
    @"exposure": _(@"Makes the video brighter or darker in stops, as on a camera. One stop doubles or halves the light"),
    @"temperature": _(@"The white balance in kelvin. Lower values are warmer, higher values are cooler, 6500 K is daylight"),
    @"blur": _(@"Blurs the video. A larger radius blurs more; use it for backgrounds or to hide something"),
    @"sharpen": _(@"Raises the contrast at edges, so that the video looks sharper. Too much shows noise and halos"),
    @"crop": _(@"Cuts off this much of the frame at this edge. Use it to remove black bars or something at the border"),
    @"resize": _(@"Resizes the video to this many pixels, independent of its aspect ratio"),
    @"opacity": _(@"How opaque the video is. At 0 percent it is fully transparent"),
    @"mask": _(@"Shows only what is inside the mask. This sets its shape, size, center or how soft its edge is, in percent of the frame")
  }[effectID];
}

- (NSString *)labelForParameter:(NSString *)name
{
  /* Parameter names are keys; the strings file gives them words. */
  return [NSString stringWithFormat: @"%@:", _(name)];
}

- (VEInspectorRow *)headingNamed:(NSString *)identifier
                           title:(NSString *)title
                          remove:(void (^)(VEClip *clip))remove
{
  __block InspectorController *inspector = self;
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: identifier kind: VEInspectorRowHeading
                                label: title];
  row.toolTip = _(@"Take this effect off the clip");
  row.perform = ^(id sender) {
    (void)sender;
    [inspector changeClipsNamed: _(@"Remove Effect") mutation: remove];
  };
  return row;
}

- (VEInspectorSection *)effectsSectionForClip:(VEClip *)clip
                                  withPicture:(BOOL)picture
                                        sound:(BOOL)sound
{
  __block InspectorController *inspector = self;
  VEInspectorSection *section =
    [VEInspectorSection sectionWithIdentifier: @"effects"
                                        title: _(@"Effects")];
  if (picture)
    for (NSUInteger i = 0; i < [clip.effects count]; i++)
      [self addRowsForEffect: clip.effects[i] atIndex: i to: section];
  if (sound)
    for (NSUInteger i = 0; i < [clip.audioEffects count]; i++)
      [self addRowsForAudioEffect: clip.audioEffects[i] atIndex: i
                               to: section];

  NSString *note = [self noteOnEffects];
  if (note != nil)
    [section.rows addObject: [VEInspectorRow noteWithText: note]];

  if (picture)
    {
      VEInspectorRow *add =
        [VEInspectorRow rowWithIdentifier: @"effects.add"
                                     kind: VEInspectorRowButton
                                    label: _(@"Add Video Effect")];
      add.toolTip =
        _(@"Choose a video effect for the clip, such as Brightness, Blur or a Lookup Table");
      add.perform = ^(id sender) {
        [inspector popUpMenu: [inspector pictureEffectsMenu] at: sender];
      };
      [section.rows addObject: add];
      /* Color Grade gets its own button, not just a place in the menu: it is
       * the answer to "how do I correct the colors", and nobody asking that
       * should have to know where it is filed. */
      VEInspectorRow *grade =
        [VEInspectorRow rowWithIdentifier: @"effects.grade"
                                     kind: VEInspectorRowButton
                                    label: _(@"Color Grade...")];
      grade.toolTip =
        _(@"Color correction with lift, gamma and gain. They set the shadows, the midtones and the highlights for red, green and blue");
      grade.perform = ^(id sender) {
        (void)sender;
        [inspector addEffectWithID: @"grade"];
      };
      grade.enabled = ![self allClipsHaveEffect: @"grade"];
      [section.rows addObject: grade];
    }
  if (sound)
    {
      VEInspectorRow *add =
        [VEInspectorRow rowWithIdentifier: @"effects.add-sound"
                                     kind: VEInspectorRowButton
                                    label: _(@"Add Audio Effect")];
      add.toolTip =
        _(@"Choose an audio effect for the clip, such as a Compressor, Reverb or Noise Reduction");
      add.perform = ^(id sender) {
        [inspector popUpMenu: [inspector soundEffectsMenu] at: sender];
      };
      [section.rows addObject: add];
    }
  return section;
}

/* Says why the list is empty, or incomplete for several clips. */
- (NSString *)noteOnEffects
{
  NSMutableSet *lists = [NSMutableSet set];
  BOOL any = NO;
  for (VEClip *clip in [self shownClips])
    {
      NSMutableArray *names = [NSMutableArray array];
      for (VEEffect *effect in clip.effects)
        [names addObject: effect.effectID];
      for (VEAudioEffect *effect in clip.audioEffects)
        [names addObject: @(effect.effectType)];
      any = any || [names count] > 0;
      [lists addObject: names];
    }
  if (!any)
    return _(@"No effects applied");
  if ([lists count] > 1)
    return _(@"Effects that only some of the clips have are not shown here.");
  return nil;
}

- (void)addRowsForEffect:(VEEffect *)effect
                 atIndex:(NSUInteger)index
                      to:(VEInspectorSection *)section
{
  __block InspectorController *inspector = self;
  NSString *effectID = effect.effectID;
  NSString *prefix = [NSString stringWithFormat: @"effect.%lu.%@",
                               (unsigned long)index, effectID];
  VEEffectDefinition *definition =
    [VEEffectCatalog definitionForEffectID: effectID];
  NSString *title = definition != nil ? _(definition.label) : effectID;
  [section.rows addObject:
    [self headingNamed: prefix title: title remove: ^(VEClip *clip) {
      [clip.effects removeObjectAtIndex: index];
    }]];

  for (VEEffectParameterSpec *spec in definition.parameters)
    {
      NSString *name = spec.name;
      VEInspectorUnit unit = [self unitOfParameter: spec ofEffect: definition];
      double factor = unit.factor;
      VEInspectorRow *row = [VEInspectorRow
        numberWithIdentifier: [NSString stringWithFormat: @"%@.%@", prefix,
                                        name]
                       label: [self labelForParameter: name]
                     minimum: spec.minimumValue * factor
                     maximum: spec.maximumValue * factor
                      format: unit.format];
      row.undoName = _(@"Set Effect Parameter");
      row.toolTip = [self explanationOfParameter: name ofEffect: effectID]
        ?: [NSString stringWithFormat: @"%@: %@", title, _(name)];
      row.defaultValue = @(spec.defaultValue * factor);
      row.value = ^id (VEClip *clip) {
        return @([clip.effects[index] valueForParameterNamed: name] * factor);
      };
      row.change = ^(VEClip *clip, id value) {
        [clip.effects[index] setNumber: [value doubleValue] / factor
                     forParameterNamed: name];
      };
      [section.rows addObject: row];
    }

  if (!definition.needsFile)
    return;
  NSString *file = [effect.filePath lastPathComponent];
  VEInspectorRow *choose = [VEInspectorRow
    rowWithIdentifier: [prefix stringByAppendingString: @".file"]
                 kind: VEInspectorRowButton
                label: [file length] > 0
                         ? [NSString stringWithFormat: _(@"File: %@"), file]
                         : _(@"Choose File...")];
  choose.toolTip =
    _(@"Choose the file of the lookup table (LUT). It replaces each color by another one, for a finished look or for log footage from a camera");
  choose.perform = ^(id sender) {
    (void)sender;
    NSString *path = [inspector chooseEffectFile];
    if (path != nil)
      [inspector setFile: path forEffectAtIndex: index];
  };
  [section.rows addObject: choose];
}

#pragma mark - Sound effects

/* What can be set for each kind of sound effect: parameter, label, unit,
 * factor, smallest, largest and first value as shown. */
- (NSArray<NSArray *> *)parametersOfAudioEffect:(VEAudioEffectType)type
{
  switch (type)
    {
      case VEAudioEffectTypeEQ:
        return @[ @[ @"gain", _(@"Gain:"), @"%.1f dB", @1, @-12, @12, @0,
                     _(@"How much the equalizer raises or lowers the level, in decibels") ] ];
      case VEAudioEffectTypeCompressor:
        return @[
          @[ @"threshold", _(@"Threshold:"), @"%.0f dB", @1, @-60, @0, @-20,
             _(@"The level above which the compressor turns the audio down. Lower values compress more of it") ],
          @[ @"ratio", _(@"Ratio:"), @"%.1f : 1", @1, @1, @20, @4,
             _(@"How strongly the level above the threshold is reduced. At 4 : 1, four decibels too many become one") ],
          @[ @"attack", _(@"Attack:"), @"%.0f ms", @1, @1, @200, @10,
             _(@"How quickly the compressor reacts when the level goes above the threshold. A longer attack keeps the punch of drums and consonants") ],
          @[ @"release", _(@"Release:"), @"%.0f ms", @1, @10, @1000, @100,
             _(@"How quickly the compressor stops when the level is below the threshold again. Too short a release makes the audio pump") ] ];
      case VEAudioEffectTypeReverb:
        return @[
          @[ @"roomSize", _(@"Room Size:"), @"%.0f %%", @100, @0, @100, @50,
             _(@"The size of the simulated room. A larger room reverberates longer") ],
          @[ @"damping", _(@"Damping:"), @"%.0f %%", @100, @0, @100, @50,
             _(@"How much of the high frequencies the walls absorb. More damping sounds warmer and duller") ],
          @[ @"wetDry", _(@"Wet/Dry:"), @"%.0f %%", @100, @0, @100, @30,
             _(@"The mix of the original (dry) and the reverberated (wet) audio. 0 percent is all dry") ] ];
      case VEAudioEffectTypeNoiseReduction:
        return @[ @[ @"strength", _(@"Strength:"), @"%.0f %%", @100, @0, @100,
                     @50,
                     _(@"How much steady background noise, such as hiss or hum, is removed. Too much makes voices sound hollow") ] ];
      case VEAudioEffectTypeNormalize:
        /* Broadcast loudness, the level most material is mastered to. */
        return @[ @[ @"target", _(@"Target Loudness:"), @"%.0f LUFS", @1, @-40, @-6,
                     @-23,
                     _(@"The average loudness the clip is brought to, in LUFS. -23 is the standard for television, -14 is common on the web") ] ];
    }
  return @[];
}

- (void)addRowsForAudioEffect:(VEAudioEffect *)effect
                      atIndex:(NSUInteger)index
                           to:(VEInspectorSection *)section
{
  NSString *prefix = [NSString stringWithFormat: @"sound-effect.%lu.%ld",
                               (unsigned long)index, (long)effect.effectType];
  [section.rows addObject:
    [self headingNamed: prefix
                 title: _([VEAudioEffect humanLabelForType: effect.effectType])
                remove: ^(VEClip *clip) {
      [clip.audioEffects removeObjectAtIndex: index];
    }]];
  for (NSArray *parameter in [self parametersOfAudioEffect: effect.effectType])
    {
      NSString *name = parameter[0];
      double factor = [parameter[3] doubleValue];
      VEInspectorRow *row = [VEInspectorRow
        numberWithIdentifier: [NSString stringWithFormat: @"%@.%@", prefix,
                                        name]
                       label: parameter[1]
                     minimum: [parameter[4] doubleValue]
                     maximum: [parameter[5] doubleValue]
                      format: parameter[2]];
      row.undoName = _(@"Change Audio Effect");
      row.toolTip = parameter[7];
      row.defaultValue = parameter[6];
      row.value = ^id (VEClip *clip) {
        return @([clip.audioEffects[index] valueForParameterNamed: name]
                 * factor);
      };
      row.change = ^(VEClip *clip, id value) {
        [clip.audioEffects[index] setNumber: [value doubleValue] / factor
                          forParameterNamed: name];
      };
      [section.rows addObject: row];
    }
}

- (void)addAudioEffectOfType:(NSMenuItem *)sender
{
  VEAudioEffectType type = (VEAudioEffectType)[sender tag];
  NSArray *parameters = [self parametersOfAudioEffect: type];
  [self changeClipsNamed: _(@"Add Audio Effect") mutation: ^(VEClip *clip) {
    VEAudioEffect *effect = [[VEAudioEffect alloc] init];
    effect.effectType = type;
    for (NSArray *parameter in parameters)
      [effect setNumber: [parameter[6] doubleValue]
                           / [parameter[3] doubleValue]
          forParameterNamed: parameter[0]];
    [clip.audioEffects addObject: effect];
    [effect release];
  }];
}

@end

#pragma mark - Adding picture effects

@implementation InspectorController (Effects)

/* The same as from the Clip menu, where it is done. */
- (void)addEffectWithID:(NSString *)effectID
{
  TimelineController *timeline = _document.timelineController;
  /* Without its file the film cannot be shown at all. */
  if ([VEEffectCatalog definitionForEffectID: effectID].needsFile)
    [timeline chooseFileForEffectWithID: effectID];
  else
    [timeline addEffectWithIDToSelectedClips: effectID file: nil];
}

- (void)addPictureEffect:(NSMenuItem *)sender
{
  [self addEffectWithID: [sender representedObject]];
}

- (void)addLook:(NSMenuItem *)sender
{
  [_document.timelineController
    addLookWithIDToSelectedClips: [sender representedObject]];
}

/* The file an effect works from, such as a lookup table. */
- (void)setFile:(NSString *)path forEffectAtIndex:(NSUInteger)index
{
  NSString *chosen = [[path copy] autorelease];
  [self changeClipsNamed: _(@"Lookup Table") mutation: ^(VEClip *clip) {
    clip.effects[index].filePath = chosen;
  }];
}

@end

#pragma mark - Menus

@implementation InspectorController (EffectMenus)


- (NSMenuItem *)addItemWithTitle:(NSString *)title
                          action:(SEL)action
                              to:(NSMenu *)menu
{
  NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle: title
                                                   action: action
                                            keyEquivalent: @""];
  [item setTarget: self];
  return item;
}

/* A clip has each effect once. */
- (BOOL)allClipsHaveEffect:(NSString *)effectID
{
  for (VEClip *clip in _clips)
    if (![_document.timelineController clip: clip hasEffectWithID: effectID])
      return NO;
  return YES;
}

- (NSMenu *)pictureEffectsMenu
{
  NSMenu *menu = [[[NSMenu alloc] init] autorelease];
  NSArray *groups = @[
    @[ @(VEEffectCategoryColor), _(@"Color") ],
    @[ @(VEEffectCategoryBlur), _(@"Blur") ],
    @[ @(VEEffectCategorySharpen), _(@"Sharpen") ],
    @[ @(VEEffectCategoryDistort), _(@"Distort") ],
    @[ @(VEEffectCategoryTransform), _(@"Transform") ],
    @[ @(VEEffectCategoryLook), _(@"Looks") ],
    @[ @(VEEffectCategoryOther), _(@"Other") ]
  ];
  for (NSArray *group in groups)
    {
      VEEffectCategory category = [group[0] integerValue];
      NSMenu *submenu = [[[NSMenu alloc] initWithTitle: group[1]] autorelease];
      [submenu setAutoenablesItems: NO];
      for (VEEffectDefinition *effect in
             [VEEffectCatalog effectsInCategory: category])
        {
          NSMenuItem *item =
            [self addItemWithTitle: _(effect.label)
                            action: @selector(addPictureEffect:) to: submenu];
          [item setRepresentedObject: effect.effectID];
          [item setEnabled: ![self allClipsHaveEffect: effect.effectID]];
        }
      if (category == VEEffectCategoryLook)
        {
          /* A lookup table is loaded, a look is applied in one click. */
          if ([submenu numberOfItems] > 0)
            [submenu addItem: [NSMenuItem separatorItem]];
          for (VEEffectPreset *look in [VEEffectCatalog allPresets])
            [[self addItemWithTitle: _(look.label) action: @selector(addLook:)
                                 to: submenu]
              setRepresentedObject: look.presetID];
        }
      if ([submenu numberOfItems] == 0)
        continue;
      id item = [menu addItemWithTitle: group[1] action: NULL
                         keyEquivalent: @""];
      [menu setSubmenu: submenu forItem: item];
    }
  return menu;
}

- (NSMenu *)soundEffectsMenu
{
  NSMenu *menu = [[[NSMenu alloc] init] autorelease];
  for (NSNumber *type in @[ @(VEAudioEffectTypeNormalize),
                            @(VEAudioEffectTypeNoiseReduction),
                            @(VEAudioEffectTypeCompressor),
                            @(VEAudioEffectTypeEQ),
                            @(VEAudioEffectTypeReverb) ])
    [[self addItemWithTitle:
             _([VEAudioEffect humanLabelForType: [type integerValue]])
                     action: @selector(addAudioEffectOfType:) to: menu]
      setTag: [type integerValue]];
  return menu;
}

/* The lookup table somebody picks, or nil. */
- (NSString *)chooseEffectFile
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle: _(@"Choose Lookup Table")];
  [panel setCanChooseFiles: YES];
  [panel setCanChooseDirectories: NO];
  [panel setAllowsMultipleSelection: NO];
  [panel setAllowedFileTypes: @[ @"cube", @"3dl", @"dat", @"m3d" ]];
  if ([panel runModal] != NSOKButton)
    return nil;
  return [[panel URL] path];
}

- (void)popUpMenu:(NSMenu *)menu at:(NSView *)button
{
  NSPoint corner = NSMakePoint(NSMinX([button bounds]),
                               NSMaxY([button bounds]));
  NSEvent *event =
    [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown
                       location: [button convertPoint: corner toView: nil]
                  modifierFlags: 0
                      timestamp: 0
                   windowNumber: [[button window] windowNumber]
                        context: nil
                    eventNumber: 0
                     clickCount: 1
                       pressure: 1.0];
  [NSMenu popUpContextMenu: menu withEvent: event forView: button];
}

@end
