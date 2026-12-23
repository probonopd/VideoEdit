/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEEffectCatalog.h"

NSString *VEEffectCategoryDisplayName(VEEffectCategory category)
{
  switch (category)
    {
      case VEEffectCategoryColor: return @"Color";
      case VEEffectCategoryBlur: return @"Blur";
      case VEEffectCategoryDistort: return @"Distort";
      case VEEffectCategorySharpen: return @"Sharpen";
      case VEEffectCategoryTransform: return @"Transform";
      case VEEffectCategoryLook: return @"Looks";
      case VEEffectCategoryOther: return @"Other";
    }
  return @"Other";
}

/* Filled in after the object is made. */
@interface VEEffectParameterSpec (Plugin)
- (void)assignProperty:(NSString *)property;
- (void)assignHelpText:(NSString *)text;
@end

@interface VEEffectDefinition (Plugin)
- (void)assignService:(NSString *)service;
- (void)assignHelpText:(NSString *)text;
@end

/* The help texts of the built-in effects by effect ID, then by the name of
 * the parameter; the effect itself is under the empty name. */
static NSDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *
VEEffectHelpTexts(void)
{
  return @{
    @"brightness": @{
      @"":
        @"Multiplies the brightness of every pixel. Use Exposure or Gamma "
        @"when bright areas must not lose their detail.",
      @"level":
        @"The factor for the brightness: 1 leaves the picture as it is, 2 "
        @"is twice as bright." },
    @"contrast": @{
      @"":
        @"Widens or narrows the distance between dark and bright. More "
        @"contrast looks crisper, too much of it clips shadows and "
        @"highlights.",
      @"level":
        @"The strength of the contrast: 1 leaves the picture as it is, 0 is "
        @"flat grey." },
    @"saturation": @{
      @"":
        @"Sets how strong the colors are. Skin shows first when it is too "
        @"much.",
      @"level":
        @"The strength of the colors: 0 is black and white, 1 leaves them "
        @"as they are." },
    @"mask": @{
      @"":
        @"Keeps the picture inside a rectangle or an ellipse and makes the "
        @"rest transparent. On an overlay track the track below shows "
        @"there.",
      @"ellipse":
        @"The shape of the mask: 0 is a rectangle, 1 an ellipse.",
      @"center-x":
        @"Where the center of the mask is from left (0) to right (1).",
      @"center-y":
        @"Where the center of the mask is from top (0) to bottom (1).",
      @"width":
        @"The width of the mask as a part of the frame width.",
      @"height":
        @"The height of the mask as a part of the frame height.",
      @"softness":
        @"How gradually the edge of the mask fades out. A little feather "
        @"hides the edge." },
    @"mosaic": @{
      @"":
        @"Hides a part of the picture behind large squares, for example a "
        @"name or a password. Make the squares larger than the letters. To "
        @"hide something only for a while, split the clip.",
      @"center-x":
        @"Where the center of the hidden area is from left (0) to right (1).",
      @"center-y":
        @"Where the center of the hidden area is from top (0) to bottom (1).",
      @"width":
        @"The width of the hidden area as a part of the width of the "
        @"picture.",
      @"height":
        @"The height of the hidden area as a part of the height of the "
        @"picture.",
      @"block":
        @"The size of the squares in percent of the height of the picture. "
        @"The larger they are, the less can be guessed." },
    @"clicks": @{
      @"":
        @"Draws a ring around the pointer where the mouse was clicked in a "
        @"screen recording. The clicks come from the file that VideoEdit "
        @"wrote beside the recording.",
      @"size":
        @"The width of a ring in percent of the height of the recording.",
      @"hue":
        @"The color of the rings as an angle on the color wheel: 0 is red, "
        @"50 yellow, 120 green, 240 blue.",
      @"opacity":
        @"How much the rings cover of what is under them: 1 covers it, 0 "
        @"makes them invisible." },
    @"lut": @{
      @"":
        @"A LUT (lookup table) from a .cube or .3dl file replaces every "
        @"color by another one. It gives log footage its normal colors or a "
        @"film its look." },
    @"grade": @{
      @"":
        @"Primary color grading in three ranges: Lift for the shadows, "
        @"Gamma for the midtones, Gain for the highlights, each for red, "
        @"green and blue.",
      @"lift-r":
        @"Raises the red in the shadows. 0 leaves it as it is.",
      @"lift-g":
        @"Raises the green in the shadows. 0 leaves it as it is.",
      @"lift-b":
        @"Raises the blue in the shadows. 0 leaves it as it is.",
      @"gamma-r":
        @"Brightens or darkens the red in the midtones; black and white "
        @"stay. 1 leaves it as it is.",
      @"gamma-g":
        @"Brightens or darkens the green in the midtones; black and white "
        @"stay. 1 leaves it as it is.",
      @"gamma-b":
        @"Brightens or darkens the blue in the midtones; black and white "
        @"stay. 1 leaves it as it is.",
      @"gain-r":
        @"Multiplies the red, which changes the highlights most. 1 leaves "
        @"it as it is.",
      @"gain-g":
        @"Multiplies the green, which changes the highlights most. 1 leaves "
        @"it as it is.",
      @"gain-b":
        @"Multiplies the blue, which changes the highlights most. 1 leaves "
        @"it as it is." },
    @"temperature": @{
      @"":
        @"Corrects the white balance. Use it when white looks blue or "
        @"orange because the camera was set for another light.",
      @"kelvin":
        @"The color temperature in kelvin: 6500 K is neutral, lower values "
        @"are warmer, higher ones cooler." },
    @"exposure": @{
      @"":
        @"Makes the picture brighter or darker in stops, the way the "
        @"aperture of a camera does.",
      @"stops":
        @"The change in stops (EV): each one doubles or halves the light." },
    @"blur": @{
      @"":
        @"Replaces every pixel by the average of the square around it (box "
        @"blur). Use it for backgrounds, or to hide a face or a number "
        @"plate.",
      @"radius":
        @"How far the blur reaches, in pixels of the film." },
    @"crop": @{
      @"":
        @"Cuts off the edges of the picture. The rest stays where it is, "
        @"and what lies below shows at the edges.",
      @"left":
        @"How much is cut off at the left, in percent of the width.",
      @"top":
        @"How much is cut off at the top, in percent of the height.",
      @"right":
        @"How much is cut off at the right, in percent of the width.",
      @"bottom":
        @"How much is cut off at the bottom, in percent of the height." },
    @"resize": @{
      @"":
        @"Shows the picture at a given size in pixels of the film, in the "
        @"middle of the frame.",
      @"width":
        @"The width of the picture in pixels of the film.",
      @"height":
        @"The height of the picture in pixels of the film." },
    @"opacity": @{
      @"":
        @"Lets the track below shine through the picture.",
      @"opacity":
        @"How opaque the picture is: 1 hides what lies below, 0 is "
        @"invisible." },
    @"sharpen": @{
      @"":
        @"Sharpens by raising the contrast at edges (unsharp mask). It "
        @"makes soft footage crisper but cannot bring back a missed focus.",
      @"amount":
        @"How much the contrast at edges is raised. High values show halos "
        @"and noise." }
  };
}

@implementation VEEffectParameterSpec
{
  NSString *_name;
  NSString *_property;
  NSString *_helpText;
}

@synthesize property = _property;
@synthesize helpText = _helpText;

- (void)dealloc
{
  [_name release];
  [_property release];
  [_helpText release];
  [super dealloc];
}

- (void)assignHelpText:(NSString *)text
{
  [_helpText release];
  _helpText = [text copy];
}

- (void)assignProperty:(NSString *)property
{
  [_property release];
  _property = [property copy];
}

@synthesize name = _name;
@synthesize defaultValue = _defaultValue;
@synthesize minimumValue = _minimumValue;
@synthesize maximumValue = _maximumValue;

- (instancetype)initWithName:(NSString *)name
                  default:(double)def
                      min:(double)minV
                      max:(double)maxV
{
  self = [super init];
  if (self != nil)
    {
      _name = [name copy];
      _defaultValue = def;
      _minimumValue = minV;
      _maximumValue = maxV;
    }
  return self;
}

@end

@implementation VEEffectDefinition
{
  NSDictionary<NSString *, VEEffectParameterSpec *> *_byName;
  BOOL _needsFile;
  NSString *_service;
  NSString *_helpText;
}

@synthesize service = _service;
@synthesize helpText = _helpText;

- (void)dealloc
{
  [_effectID release];
  [_label release];
  [_parameters release];
  [_byName release];
  [_service release];
  [_helpText release];
  [super dealloc];
}

- (void)assignHelpText:(NSString *)text
{
  [_helpText release];
  _helpText = [text copy];
}

- (void)assignService:(NSString *)service
{
  [_service release];
  _service = [service copy];
}

@synthesize effectID = _effectID;
@synthesize needsFile = _needsFile;
@synthesize label = _label;
@synthesize category = _category;
@synthesize parameters = _parameters;

- (instancetype)initWithID:(NSString *)effectID
                      label:(NSString *)label
                    category:(VEEffectCategory)category
                 parameters:(NSArray<VEEffectParameterSpec *> *)params
{
  self = [super init];
  if (self != nil)
    {
      _effectID = [effectID copy];
      _label = [label copy];
      _category = category;
      _parameters = [params copy];
      NSMutableDictionary *byName = [NSMutableDictionary dictionary];
      for (VEEffectParameterSpec *p in params)
        byName[p.name] = p;
      _byName = [byName retain];
      /* Only the lookup table works from a file so far. */
      _needsFile = [@[ @"lut", @"clicks" ] containsObject: effectID];
    }
  return self;
}

- (VEEffectParameterSpec *)parameterNamed:(NSString *)name
{
  return _byName[name];
}

@end

@implementation VEEffectPreset

@synthesize presetID = _presetID;
@synthesize label = _label;
@synthesize categoryName = _categoryName;
@synthesize effectSpecs = _effectSpecs;

- (instancetype)initWithID:(NSString *)presetID
                      label:(NSString *)label
               categoryName:(NSString *)categoryName
                effectSpecs:(NSArray<NSDictionary<NSString *, id> *> *)effectSpecs
{
  self = [super init];
  if (self != nil)
    {
      _presetID = [presetID copy];
      _label = [label copy];
      _categoryName = [categoryName copy];
      _effectSpecs = [effectSpecs copy];
    }
  return self;
}

@end

/* Built once per process; model objects are main-thread-only per SPEC 37,
 * so no locking is needed here. */
static NSMutableArray<VEEffectDefinition *> *VEEffectCatalogPlugins(void);
static NSArray<VEEffectDefinition *> *VEEffectCatalogBuiltIns(void);

/* The built-in effects followed by those from plugins. */
static NSArray<VEEffectDefinition *> *VEEffectCatalogDefinitions(void)
{
  return [VEEffectCatalogBuiltIns()
           arrayByAddingObjectsFromArray: VEEffectCatalogPlugins()];
}

static NSArray<VEEffectDefinition *> *VEEffectCatalogBuiltIns(void)
{
  static NSArray *defs = nil;
  if (defs == nil)
    {
      VEEffectParameterSpec *bLevel =
        [[VEEffectParameterSpec alloc] initWithName: @"level"
                                            default: 1.0 min: 0.0 max: 3.0];
      VEEffectParameterSpec *cLevel =
        [[VEEffectParameterSpec alloc] initWithName: @"level"
                                            default: 1.0 min: 0.0 max: 2.0];
      VEEffectParameterSpec *sLevel =
        [[VEEffectParameterSpec alloc] initWithName: @"level"
                                            default: 1.0 min: 0.0 max: 2.0];
      VEEffectParameterSpec *blurRadius =
        [[VEEffectParameterSpec alloc] initWithName: @"radius"
                                            default: 0.0 min: 0.0 max: 50.0];
      /* crop is percent of frame per edge so it survives resolution changes */
      VEEffectParameterSpec *cropLeft =
        [[VEEffectParameterSpec alloc] initWithName: @"left"
                                            default: 0.0 min: 0.0 max: 100.0];
      VEEffectParameterSpec *cropTop =
        [[VEEffectParameterSpec alloc] initWithName: @"top"
                                            default: 0.0 min: 0.0 max: 100.0];
      VEEffectParameterSpec *cropRight =
        [[VEEffectParameterSpec alloc] initWithName: @"right"
                                            default: 0.0 min: 0.0 max: 100.0];
      VEEffectParameterSpec *cropBottom =
        [[VEEffectParameterSpec alloc] initWithName: @"bottom"
                                            default: 0.0 min: 0.0 max: 100.0];
      VEEffectParameterSpec *resizeWidth =
        [[VEEffectParameterSpec alloc] initWithName: @"width"
                                           default: 1920.0
                                               min: 16.0 max: 7680.0];
      VEEffectParameterSpec *resizeHeight =
        [[VEEffectParameterSpec alloc] initWithName: @"height"
                                           default: 1080.0
                                               min: 16.0 max: 4320.0];
      VEEffectParameterSpec *opacityLevel =
        [[VEEffectParameterSpec alloc] initWithName: @"opacity"
                                            default: 1.0 min: 0.0 max: 1.0];
      /* A grade in three bands per channel: what the shadows, the
       * middle and the highlights do. Neutral is lift 0, gamma 1,
       * gain 1. */
      NSMutableArray<VEEffectParameterSpec *> *gradeParameters =
        [NSMutableArray array];
      for (NSString *channel in @[ @"r", @"g", @"b" ])
        [gradeParameters addObject:
          [[VEEffectParameterSpec alloc]
              initWithName: [@"lift-" stringByAppendingString: channel]
                   default: 0.0 min: 0.0 max: 0.5]];
      for (NSString *channel in @[ @"r", @"g", @"b" ])
        [gradeParameters addObject:
          [[VEEffectParameterSpec alloc]
              initWithName: [@"gamma-" stringByAppendingString: channel]
                   default: 1.0 min: 0.1 max: 3.0]];
      for (NSString *channel in @[ @"r", @"g", @"b" ])
        [gradeParameters addObject:
          [[VEEffectParameterSpec alloc]
              initWithName: [@"gain-" stringByAppendingString: channel]
                   default: 1.0 min: 0.0 max: 3.0]];

      /* A shape the picture is kept inside of: where its middle sits
       * and how large it is, as fractions of the frame, and how soft its
       * edge is. 0 is a rectangle, 1 an ellipse. */
      NSArray<VEEffectParameterSpec *> *maskParameters = @[
        [[VEEffectParameterSpec alloc] initWithName: @"ellipse"
                                            default: 1.0 min: 0.0 max: 1.0],
        [[VEEffectParameterSpec alloc] initWithName: @"center-x"
                                            default: 0.5 min: 0.0 max: 1.0],
        [[VEEffectParameterSpec alloc] initWithName: @"center-y"
                                            default: 0.5 min: 0.0 max: 1.0],
        [[VEEffectParameterSpec alloc] initWithName: @"width"
                                            default: 0.6 min: 0.0 max: 1.0],
        [[VEEffectParameterSpec alloc] initWithName: @"height"
                                            default: 0.6 min: 0.0 max: 1.0],
        [[VEEffectParameterSpec alloc] initWithName: @"softness"
                                            default: 0.05 min: 0.0 max: 0.5]
      ];

      /* Kelvin like a camera's white balance: lower is warmer. */
      VEEffectParameterSpec *temperatureKelvin =
        [[VEEffectParameterSpec alloc] initWithName: @"kelvin"
                                            default: 6500.0
                                                min: 2000.0
                                                max: 12000.0];
      /* Stops, as on a camera; zero leaves the picture alone. */
      VEEffectParameterSpec *exposureStops =
        [[VEEffectParameterSpec alloc] initWithName: @"stops"
                                            default: 0.0 min: -3.0 max: 3.0];
      VEEffectParameterSpec *sharpenAmount =
        [[VEEffectParameterSpec alloc] initWithName: @"amount"
                                            default: 0.0 min: 0.0 max: 5.0];

      defs = [@[
        [[VEEffectDefinition alloc] initWithID: @"brightness"
                                         label: @"Brightness"
                                       category: VEEffectCategoryColor
                                    parameters: @[ bLevel ]],
        [[VEEffectDefinition alloc] initWithID: @"contrast"
                                         label: @"Contrast"
                                       category: VEEffectCategoryColor
                                    parameters: @[ cLevel ]],
        [[VEEffectDefinition alloc] initWithID: @"saturation"
                                         label: @"Saturation"
                                       category: VEEffectCategoryColor
                                    parameters: @[ sLevel ]],
        [[VEEffectDefinition alloc] initWithID: @"mask"
                                         label: @"Shape Mask"
                                       category: VEEffectCategoryTransform
                                    parameters: maskParameters],
        [[VEEffectDefinition alloc] initWithID: @"lut"
                                         label: @"LUT"
                                       category: VEEffectCategoryLook
                                    parameters: @[]],
        [[VEEffectDefinition alloc] initWithID: @"grade"
                                         label: @"Lift, Gamma, Gain"
                                       category: VEEffectCategoryColor
                                    parameters: gradeParameters],
        [[VEEffectDefinition alloc] initWithID: @"temperature"
                                         label: @"Color Temperature"
                                       category: VEEffectCategoryColor
                                    parameters: @[ temperatureKelvin ]],
        [[VEEffectDefinition alloc] initWithID: @"exposure"
                                         label: @"Exposure"
                                       category: VEEffectCategoryColor
                                    parameters: @[ exposureStops ]],
        [[VEEffectDefinition alloc] initWithID: @"blur"
                                         label: @"Box Blur"
                                       category: VEEffectCategoryBlur
                                    parameters: @[ blurRadius ]],
        [[VEEffectDefinition alloc] initWithID: @"crop"
                                         label: @"Crop"
                                       category: VEEffectCategoryTransform
                                    parameters:
                                        @[ cropLeft, cropTop,
                                           cropRight, cropBottom ]],
        [[VEEffectDefinition alloc] initWithID: @"resize"
                                         label: @"Resize"
                                       category: VEEffectCategoryTransform
                                    parameters:
                                        @[ resizeWidth, resizeHeight ]],
        [[VEEffectDefinition alloc] initWithID: @"opacity"
                                         label: @"Opacity"
                                       category: VEEffectCategoryColor
                                    parameters: @[ opacityLevel ]],
        [[VEEffectDefinition alloc] initWithID: @"mosaic"
                                         label: @"Mosaic"
                                       category: VEEffectCategoryBlur
                                    parameters: @[
          [[VEEffectParameterSpec alloc] initWithName: @"center-x"
                                              default: 0.5 min: 0.0 max: 1.0],
          [[VEEffectParameterSpec alloc] initWithName: @"center-y"
                                              default: 0.5 min: 0.0 max: 1.0],
          [[VEEffectParameterSpec alloc] initWithName: @"width"
                                              default: 0.25 min: 0.01 max: 1.0],
          [[VEEffectParameterSpec alloc] initWithName: @"height"
                                              default: 0.25 min: 0.01 max: 1.0],
          [[VEEffectParameterSpec alloc] initWithName: @"block"
                                              default: 5.0 min: 2.0 max: 20.0]
        ]],
        [[VEEffectDefinition alloc] initWithID: @"clicks"
                                         label: @"Click Highlights"
                                       category: VEEffectCategoryOther
                                    parameters: @[
          [[VEEffectParameterSpec alloc] initWithName: @"size"
                                              default: 6.0 min: 2.0 max: 25.0],
          [[VEEffectParameterSpec alloc] initWithName: @"hue"
                                              default: 50.0 min: 0.0
                                                  max: 360.0],
          [[VEEffectParameterSpec alloc] initWithName: @"opacity"
                                              default: 0.9 min: 0.0 max: 1.0]
                                    ]],
        [[VEEffectDefinition alloc] initWithID: @"sharpen"
                                         label: @"Unsharp Mask"
                                       category: VEEffectCategorySharpen
                                    parameters: @[ sharpenAmount ]]
      ] retain];
      for (VEEffectDefinition *definition in defs)
        {
          NSDictionary<NSString *, NSString *> *texts =
            VEEffectHelpTexts()[definition.effectID];
          [definition assignHelpText: texts[@""]];
          for (VEEffectParameterSpec *spec in definition.parameters)
            [spec assignHelpText: texts[spec.name]];
        }
    }
  return defs;
}

static VEEffectCategory VEEffectCategoryFromName(NSString *name)
{
  for (VEEffectCategory category = VEEffectCategoryColor;
       category <= VEEffectCategoryOther; category++)
    if ([VEEffectCategoryDisplayName(category) isEqualToString: name])
      return category;
  return VEEffectCategoryOther;
}

/* One effect from a .veeffect plist, or nil when the file does not
 * describe one completely; nothing is filled in by guessing. */
static VEEffectDefinition *VEEffectDefinitionFromPlugin(NSDictionary *plist)
{
  if (![plist isKindOfClass: [NSDictionary class]])
    return nil;
  NSString *identity = plist[@"id"];
  NSString *label = plist[@"label"];
  NSString *service = plist[@"service"];
  NSArray *parameters = plist[@"parameters"];
  NSString *help = plist[@"help"];
  if (![identity isKindOfClass: [NSString class]] || [identity length] == 0
      || ![label isKindOfClass: [NSString class]]
      || ![service isKindOfClass: [NSString class]] || [service length] == 0
      || ![parameters isKindOfClass: [NSArray class]]
      || (help != nil && ![help isKindOfClass: [NSString class]]))
    return nil;

  NSMutableArray<VEEffectParameterSpec *> *specs = [NSMutableArray array];
  for (NSDictionary *p in parameters)
    {
      if (![p isKindOfClass: [NSDictionary class]]
          || ![p[@"name"] isKindOfClass: [NSString class]]
          || ![p[@"property"] isKindOfClass: [NSString class]]
          || (p[@"help"] != nil
              && ![p[@"help"] isKindOfClass: [NSString class]]))
        return nil;
      double minimum = [p[@"min"] doubleValue];
      double maximum = [p[@"max"] doubleValue];
      double initial = [p[@"default"] doubleValue];
      if (maximum < minimum || initial < minimum || initial > maximum)
        return nil;
      VEEffectParameterSpec *spec =
        [[VEEffectParameterSpec alloc] initWithName: p[@"name"]
                                            default: initial
                                                min: minimum
                                                max: maximum];
      [spec assignProperty: p[@"property"]];
      [spec assignHelpText: p[@"help"]];
      [specs addObject: spec];
      [spec release];
    }

  VEEffectDefinition *definition =
    [[VEEffectDefinition alloc]
        initWithID: identity
             label: label
          category: VEEffectCategoryFromName(plist[@"category"])
        parameters: specs];
  [definition assignService: service];
  [definition assignHelpText: help];
  return [definition autorelease];
}

/* The folders where plugins are looked for: Library/VideoEdit/Effects in
 * every domain, so a user, the site and the system can each add some. */
static NSArray<NSString *> *VEEffectPluginDirectories(void)
{
  NSMutableArray<NSString *> *directories = [NSMutableArray array];
  for (NSString *library in NSSearchPathForDirectoriesInDomains(
         NSLibraryDirectory, NSAllDomainsMask, YES))
    [directories addObject:
      [library stringByAppendingPathComponent: @"VideoEdit/Effects"]];
  return directories;
}

static NSMutableArray<VEEffectDefinition *> *VEEffectCatalogPlugins(void)
{
  static NSMutableArray *plugins = nil;
  if (plugins == nil)
    {
      plugins = [NSMutableArray new];
      for (NSString *directory in VEEffectPluginDirectories())
        [VEEffectCatalog addPluginsFromDirectory: directory];
    }
  return plugins;
}

static NSArray<VEEffectPreset *> *VEEffectCatalogPresets(void)
{
  static NSArray *presets = nil;
  if (presets == nil)
    {
      presets = [@[
        /* Looks/Presets combine multiple effects */
        [[VEEffectPreset alloc] initWithID: @"warm-tone"
                                     label: @"Warm Tone"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @1.1}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @1.3}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @1.05}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"cool-tone"
                                     label: @"Cool Tone"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @0.95}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @1.1}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @1.1}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"vintage"
                                     label: @"Vintage"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @1.0}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @0.7}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @1.15}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"dramatic"
                                     label: @"Dramatic"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @0.9}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @1.4}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @1.3}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"fade"
                                     label: @"Faded"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @1.15}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @0.6}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @0.85}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"vivid"
                                     label: @"Vivid"
                              categoryName: @"Looks"
                               effectSpecs: @[
                                 @{@"effectID": @"brightness", @"params": @{@"level": @1.05}},
                                 @{@"effectID": @"saturation", @"params": @{@"level": @1.5}},
                                 @{@"effectID": @"contrast", @"params": @{@"level": @1.15}}
                               ]],
        /* Blur Presets */
        [[VEEffectPreset alloc] initWithID: @"soft-blur"
                                     label: @"Soft Blur"
                              categoryName: @"Blur"
                               effectSpecs: @[
                                 @{@"effectID": @"blur", @"params": @{@"radius": @5.0}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"heavy-blur"
                                     label: @"Heavy Blur"
                              categoryName: @"Blur"
                               effectSpecs: @[
                                 @{@"effectID": @"blur", @"params": @{@"radius": @20.0}}
                               ]],
        /* Sharpen Presets */
        [[VEEffectPreset alloc] initWithID: @"subtle-sharpen"
                                     label: @"Subtle Sharpen"
                              categoryName: @"Sharpen"
                               effectSpecs: @[
                                 @{@"effectID": @"sharpen", @"params": @{@"amount": @0.5}}
                               ]],
        [[VEEffectPreset alloc] initWithID: @"strong-sharpen"
                                     label: @"Strong Sharpen"
                              categoryName: @"Sharpen"
                               effectSpecs: @[
                                 @{@"effectID": @"sharpen", @"params": @{@"amount": @2.5}}
                               ]],
      ] retain];
    }
  return presets;
}

@implementation VEEffectCatalog

+ (NSUInteger)addPluginsFromDirectory:(NSString *)directory
{
  NSMutableArray<VEEffectDefinition *> *plugins = VEEffectCatalogPlugins();
  NSUInteger added = 0;
  NSArray<NSString *> *names =
    [[NSFileManager defaultManager] contentsOfDirectoryAtPath: directory
                                                        error: NULL];
  for (NSString *name in [names sortedArrayUsingSelector: @selector(compare:)])
    {
      if (![[name pathExtension] isEqualToString: @"veeffect"])
        continue;
      NSString *path = [directory stringByAppendingPathComponent: name];
      VEEffectDefinition *definition =
        VEEffectDefinitionFromPlugin(
          [NSDictionary dictionaryWithContentsOfFile: path]);
      if (definition == nil)
        {
          NSLog(@"VideoEdit: the effect plugin %@ does not describe an "
                @"effect completely and is skipped", path);
          continue;
        }
      /* An id that is taken stays with what has it, so a plugin can
       * never change what a saved project's effect means. */
      if ([self definitionForEffectID: definition.effectID] != nil)
        {
          NSLog(@"VideoEdit: the effect plugin %@ uses the id %@, which is "
                @"already taken, and is skipped", path, definition.effectID);
          continue;
        }
      [plugins addObject: definition];
      added++;
    }
  return added;
}

+ (NSArray<NSString *> *)lookupTableFileTypes
{
  return @[ @"cube", @"3dl", @"dat", @"m3d" ];
}

+ (NSArray<VEEffectDefinition *> *)allEffects
{
  return VEEffectCatalogDefinitions();
}

+ (NSArray<VEEffectDefinition *> *)effectsInCategory:(VEEffectCategory)category
{
  NSMutableArray *result = [NSMutableArray array];
  for (VEEffectDefinition *d in VEEffectCatalogDefinitions())
    {
      if (d.category == category)
        [result addObject: d];
    }
  return result;
}

+ (NSArray<VEEffectPreset *> *)allPresets
{
  return VEEffectCatalogPresets();
}

+ (NSArray<VEEffectPreset *> *)presetsInCategory:(VEEffectCategory)category
{
  NSString *catName = VEEffectCategoryDisplayName(category);
  NSMutableArray *result = [NSMutableArray array];
  for (VEEffectPreset *p in VEEffectCatalogPresets())
    {
      if ([p.categoryName isEqualToString: catName])
        [result addObject: p];
    }
  return result;
}

+ (VEEffectDefinition *)definitionForEffectID:(NSString *)effectID
{
  for (VEEffectDefinition *d in VEEffectCatalogDefinitions())
    {
      if ([d.effectID isEqualToString: effectID])
        return d;
    }
  return nil;
}

+ (VEEffectPreset *)presetForPresetID:(NSString *)presetID
{
  for (VEEffectPreset *p in VEEffectCatalogPresets())
    {
      if ([p.presetID isEqualToString: presetID])
        return p;
    }
  return nil;
}

+ (BOOL)containsEffectWithID:(NSString *)effectID
{
  return [self definitionForEffectID: effectID] != nil;
}

+ (NSString *)humanLabelForEffectID:(NSString *)effectID
{
  return [self definitionForEffectID: effectID].label;
}

+ (VEEffectCategory)categoryForEffectID:(NSString *)effectID
{
  VEEffectDefinition *d = [self definitionForEffectID: effectID];
  return d ? d.category : VEEffectCategoryOther;
}

+ (VEEffect *)freshEffectWithID:(NSString *)effectID
{
  VEEffectDefinition *d = [self definitionForEffectID: effectID];
  if (d == nil)
    return nil;
  NSMutableDictionary *params = [NSMutableDictionary dictionary];
  for (VEEffectParameterSpec *p in d.parameters)
    params[p.name] = @(p.defaultValue);
  return [VEEffect effectWithID: effectID params: params];
}

+ (NSArray<VEEffect *> *)effectsFromPresetID:(NSString *)presetID
{
  VEEffectPreset *preset = [self presetForPresetID: presetID];
  if (preset == nil)
    return nil;
  NSMutableArray *effects = [NSMutableArray array];
  for (NSDictionary<NSString *, id> *spec in preset.effectSpecs)
    {
      NSString *eid = spec[@"effectID"];
      NSDictionary *params = spec[@"params"];
      if (eid != nil)
        {
          VEEffect *e = [VEEffect effectWithID: eid params: params];
          [effects addObject: e];
        }
    }
  return effects;
}

@end
