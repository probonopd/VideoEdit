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

- (NSString *)labelForParameter:(NSString *)name
{
  /* Parameter names are keys; the strings file gives them words. */
  return [NSString stringWithFormat: @"%@:", _(name)];
}

- (NSString *)helpOnEffect:(VEEffectDefinition *)definition
{
  return definition.helpText != nil ? _(definition.helpText) : nil;
}

/* The name of an effect with its switch, the arrows that change the order,
 * and Remove. The effects of the picture and those of the sound are lists of
 * their own: neither works on what the other does. */
- (VEInspectorRow *)headingNamed:(NSString *)identifier
                           title:(NSString *)title
                            help:(NSString *)help
                         atIndex:(NSUInteger)index
                          inList:(NSMutableArray *(^)(VEClip *clip))list
{
  __block InspectorController *inspector = self;
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: identifier kind: VEInspectorRowHeading
                                label: title];
  NSString *hint =
    _(@"Take the tick away to see the clip without this effect. Its settings are kept.");
  row.toolTip = help == nil
    ? hint : [NSString stringWithFormat: @"%@\n%@", help, hint];
  row.undoName = _(@"Switch Effect On or Off");
  row.defaultValue = @YES;
  row.value = ^id (VEClip *clip) {
    return @([(VEEffect *)list(clip)[index] enabled]);
  };
  row.change = ^(VEClip *clip, id value) {
    [(VEEffect *)list(clip)[index] setEnabled: [value boolValue]];
  };
  row.perform = ^(id sender) {
    (void)sender;
    [inspector changeClipsNamed: _(@"Remove Effect") mutation: ^(VEClip *clip) {
      [list(clip) removeObjectAtIndex: index];
    }];
  };

  NSUInteger count = NSUIntegerMax;
  for (VEClip *clip in [self shownClips])
    count = MIN(count, [list(clip) count]);
  void (^exchange)(NSUInteger, NSUInteger) = ^(NSUInteger one,
                                               NSUInteger other) {
    [inspector changeClipsNamed: _(@"Move Effect") mutation: ^(VEClip *clip) {
      [list(clip) exchangeObjectAtIndex: one withObjectAtIndex: other];
    }];
  };
  exchange = [[exchange copy] autorelease];
  if (index > 0)
    row.moveUp = ^(id sender) { (void)sender; exchange(index, index - 1); };
  if (index + 1 < count)
    row.moveDown = ^(id sender) { (void)sender; exchange(index, index + 1); };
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
        _(@"Choose a video effect for the clip, such as Brightness, Box Blur or a LUT");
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
        _(@"Choose an audio effect for the clip, such as a Compressor, Reverb or a Noise Gate");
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
    [self headingNamed: prefix title: title
                  help: [self helpOnEffect: definition] atIndex: index
                inList: ^(VEClip *clip) { return clip.effects; }]];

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
      /* A plugin need not explain itself. */
      row.toolTip = spec.helpText != nil
        ? _(spec.helpText)
        : [NSString stringWithFormat: @"%@: %@", title, _(name)];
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

  /* Click highlights know their file by themselves. */
  if (!definition.needsFile || [effect.effectID isEqualToString: @"clicks"])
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

/* How each number of a sound effect is shown: its unit, the factor to it,
 * and the smallest, largest and first value as shown. */
- (NSArray *)scaleOfParameter:(NSString *)name
                ofAudioEffect:(VEAudioEffectType)type
{
  switch (type)
    {
      case VEAudioEffectTypeEQ:
        return @[ @"%.1f dB", @1, @-12, @12, @0 ];
      case VEAudioEffectTypeCompressor:
        return @{ @"threshold": @[ @"%.0f dB", @1, @-60, @0, @-20 ],
                  @"ratio": @[ @"%.1f : 1", @1, @1, @20, @4 ],
                  @"attack": @[ @"%.0f ms", @1, @1, @200, @10 ],
                  @"release": @[ @"%.0f ms", @1, @10, @1000, @100 ] }[name];
      case VEAudioEffectTypeReverb:
        return @[ @"%.0f %%", @100, @0, @100,
                  [name isEqualToString: @"wetDry"] ? @30 : @50 ];
      case VEAudioEffectTypeNoiseReduction:
        return @[ @"%.0f %%", @100, @0, @100, @50 ];
      case VEAudioEffectTypeNormalize:
        /* Broadcast loudness, the level most material is mastered to. */
        return @[ @"%.0f LUFS", @1, @-40, @-6, @-23 ];
    }
  return nil;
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
                  help: _([VEAudioEffect helpTextForType: effect.effectType])
               atIndex: index
                inList: ^NSMutableArray *(VEClip *clip) {
                  return clip.audioEffects;
                }]];
  VEAudioEffectType type = effect.effectType;
  for (NSString *name in [VEAudioEffect parameterNamesForType: type])
    {
      NSArray *scale = [self scaleOfParameter: name ofAudioEffect: type];
      double factor = [scale[1] doubleValue];
      NSString *label = [VEAudioEffect labelForParameter: name ofType: type];
      VEInspectorRow *row = [VEInspectorRow
        numberWithIdentifier: [NSString stringWithFormat: @"%@.%@", prefix,
                                        name]
                       label: [self labelForParameter: label]
                     minimum: [scale[2] doubleValue]
                     maximum: [scale[3] doubleValue]
                      format: scale[0]];
      row.undoName = _(@"Change Audio Effect");
      row.toolTip = _([VEAudioEffect helpTextForParameter: name ofType: type]);
      row.defaultValue = scale[4];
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
  NSMutableDictionary *numbers = [NSMutableDictionary dictionary];
  for (NSString *name in [VEAudioEffect parameterNamesForType: type])
    {
      NSArray *scale = [self scaleOfParameter: name ofAudioEffect: type];
      numbers[name] = @([scale[4] doubleValue] / [scale[1] doubleValue]);
    }
  [self changeClipsNamed: _(@"Add Audio Effect") mutation: ^(VEClip *clip) {
    VEAudioEffect *effect = [[VEAudioEffect alloc] init];
    effect.effectType = type;
    for (NSString *name in numbers)
      [effect setNumber: [numbers[name] doubleValue] forParameterNamed: name];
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
  [self changeClipsNamed: _(@"LUT") mutation: ^(VEClip *clip) {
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
          [item setToolTip: [self helpOnEffect: effect]];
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
    {
      VEAudioEffectType kind = [type integerValue];
      NSMenuItem *item =
        [self addItemWithTitle: _([VEAudioEffect humanLabelForType: kind])
                        action: @selector(addAudioEffectOfType:) to: menu];
      [item setTag: kind];
      [item setToolTip: _([VEAudioEffect helpTextForType: kind])];
    }
  return menu;
}

/* The lookup table somebody picks, or nil. */
- (NSString *)chooseEffectFile
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle: _(@"Choose LUT")];
  [panel setCanChooseFiles: YES];
  [panel setCanChooseDirectories: NO];
  [panel setAllowsMultipleSelection: NO];
  [panel setAllowedFileTypes: [VEEffectCatalog lookupTableFileTypes]];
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
