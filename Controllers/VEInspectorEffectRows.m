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
                                    label: _(@"Add Picture Effect")];
      add.toolTip =
        _(@"Choose an effect that changes the picture, such as brightness or blur");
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
        _(@"Correct the colors of the shadows, the middle and the highlights");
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
                                    label: _(@"Add Sound Effect")];
      add.toolTip =
        _(@"Choose an effect that changes the sound, such as echo or less noise");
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
      row.toolTip = [NSString stringWithFormat: @"%@: %@", title, _(name)];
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
    _(@"Choose the lookup table that the colors are changed with");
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
                     _(@"How much louder or quieter") ] ];
      case VEAudioEffectTypeCompressor:
        return @[
          @[ @"threshold", _(@"Threshold:"), @"%.0f dB", @1, @-60, @0, @-20,
             _(@"Sound louder than this is made quieter") ],
          @[ @"ratio", _(@"Ratio:"), @"%.1f : 1", @1, @1, @20, @4,
             _(@"How strongly loud sound is made quieter") ],
          @[ @"attack", _(@"Attack:"), @"%.0f ms", @1, @1, @200, @10,
             _(@"How fast it reacts when the sound gets loud") ],
          @[ @"release", _(@"Release:"), @"%.0f ms", @1, @10, @1000, @100,
             _(@"How fast it lets go when the sound gets quiet again") ] ];
      case VEAudioEffectTypeReverb:
        return @[
          @[ @"roomSize", _(@"Room:"), @"%.0f %%", @100, @0, @100, @50,
             _(@"How large the room sounds") ],
          @[ @"damping", _(@"Damping:"), @"%.0f %%", @100, @0, @100, @50,
             _(@"How much the walls of the room swallow") ],
          @[ @"wetDry", _(@"Wet/Dry:"), @"%.0f %%", @100, @0, @100, @30,
             _(@"How much of the echo is mixed in") ] ];
      case VEAudioEffectTypeNoiseReduction:
        return @[ @[ @"strength", _(@"Strength:"), @"%.0f %%", @100, @0, @100,
                     @50,
                     _(@"How much noise is taken away; too much makes voices sound hollow") ] ];
      case VEAudioEffectTypeNormalize:
        /* Broadcast loudness, the level most material is mastered to. */
        return @[ @[ @"target", _(@"Loudness:"), @"%.0f LUFS", @1, @-40, @-6,
                     @-23,
                     _(@"How loud the clip should be on average. -23 is usual for television, -14 for the web") ] ];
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
      row.undoName = _(@"Change Sound Effect");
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
  [self changeClipsNamed: _(@"Add Sound Effect") mutation: ^(VEClip *clip) {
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
