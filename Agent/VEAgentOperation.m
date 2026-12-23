/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentOperation.h"

#import "VEAgentSupport.h"
#import "VEClip.h"
#import "VEFilmEdits.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProject+Clips.h"
#import "VESubtitle.h"
#import "VETimeMap.h"
#import "VETimecode.h"
#import "VETimeline.h"

#include <math.h>

static NSString * const kAs = @"as";

NSString *VESeconds(double seconds)
{
  return [NSString stringWithFormat: @"%@ s", VEAgentNumberText(seconds, 2)];
}

NSString *VEPercent(double part)
{
  return [NSString stringWithFormat: @"%@ %%",
                   VEAgentNumberText(part * 100.0, 1)];
}

NSString *VECount(NSUInteger count, NSString *what)
{
  return [NSString stringWithFormat: @"%lu %@%@", (unsigned long)count, what,
                   count == 1 ? @"" : @"s"];
}

static NSString *Joined(NSArray<NSString *> *words)
{
  return [words componentsJoinedByString: @", "];
}

/* The first characters of what was given, for an error. */
static NSString *Shown(id value)
{
  NSString *text = [value isKindOfClass: [NSString class]]
    ? [NSString stringWithFormat: @"\"%@\"", value]
    : value == nil ? @"nothing" : VEAgentJSONString(value);
  return [text length] <= 60 ? text
    : [[text substringToIndex: 57] stringByAppendingString: @"..."];
}

#pragma mark - Parameters

@implementation VEAgentParameter
{
@public
  NSString *_name;
  NSString *_sentence;
  VEAgentType _type;
  BOOL _isNeeded;
  BOOL _hasRange;
  double _minimum;
  double _maximum;
  NSString *_unit;
  id _standard;
  NSArray<NSString *> *_choices;
  NSArray<VEAgentParameter *> *_fields;
}

@synthesize name = _name;
@synthesize type = _type;
@synthesize isNeeded = _isNeeded;

- (void)dealloc
{
  [_name release];
  [_sentence release];
  [_unit release];
  [_standard release];
  [_choices release];
  [_fields release];
  [super dealloc];
}

- (VEAgentParameter *)needed
{
  _isNeeded = YES;
  return self;
}

- (VEAgentParameter *)from:(double)minimum to:(double)maximum
                      unit:(NSString *)unit
{
  _hasRange = YES;
  _minimum = minimum;
  _maximum = maximum;
  _unit = [unit copy];
  return self;
}

- (VEAgentParameter *)otherwise:(id)value
{
  _standard = [value copy];
  return self;
}

- (VEAgentParameter *)choices:(NSArray<NSString *> *)choices
{
  _choices = [choices copy];
  return self;
}

- (VEAgentParameter *)fields:(NSArray<VEAgentParameter *> *)fields
{
  _fields = [fields copy];
  return self;
}

- (NSDictionary *)ownSchema
{
  NSDictionary *text = @{ @"type": @"string" };
  NSDictionary *texts = @{ @"type": @"array", @"items": text,
                           @"minItems": @1 };
  NSDictionary *moment = @{ @"type": @[ @"number", @"string" ] };
  NSMutableDictionary *properties = [NSMutableDictionary dictionary];
  NSMutableArray *needed = [NSMutableArray array];
  switch (_type)
    {
      case VEAgentClip:
      case VEAgentTrack:
      case VEAgentMarker:
      case VEAgentSubtitle:
      case VEAgentText:
      case VEAgentName:
        return text;
      case VEAgentClips:
      case VEAgentAssets:
      case VEAgentMarkers:
      case VEAgentSubtitles:
        return texts;
      case VEAgentMoment:
        return moment;
      case VEAgentNumber:
        return @{ @"type": @"number" };
      case VEAgentInteger:
        return @{ @"type": @"integer" };
      case VEAgentIntegers:
        return @{ @"type": @"array", @"items": @{ @"type": @"integer" },
                  @"minItems": @1 };
      case VEAgentFlag:
        return @{ @"type": @"boolean" };
      case VEAgentChoice:
        return @{ @"type": @"string", @"enum": _choices };
      case VEAgentColor:
        return @{ @"type": @"string", @"pattern": @"^#[0-9A-Fa-f]{6}$" };
      case VEAgentArea:
        for (NSString *side in @[ @"x", @"y", @"width", @"height" ])
          properties[side] = @{ @"type": @"number", @"minimum": @0,
                                @"maximum": @1 };
        return @{ @"type": @"object", @"properties": properties,
                  @"required": @[ @"x", @"y", @"width", @"height" ],
                  @"additionalProperties": @NO };
      case VEAgentRanges:
        return @{ @"type": @"array", @"minItems": @1, @"items":
          @{ @"type": @"array", @"items": moment, @"minItems": @2,
             @"maxItems": @2 } };
      case VEAgentNumbers:
        return @{ @"type": @"object",
                  @"additionalProperties": @{ @"type": @"number" } };
      case VEAgentRecords:
        for (VEAgentParameter *field in _fields)
          {
            properties[field->_name] = [field schema];
            if (field->_isNeeded)
              [needed addObject: field->_name];
          }
        return @{ @"type": @"array", @"items":
          @{ @"type": @"object", @"properties": properties,
             @"required": needed, @"additionalProperties": @NO } };
    }
  return nil;
}

- (NSDictionary *)schema
{
  NSMutableDictionary *schema =
    [NSMutableDictionary dictionaryWithDictionary: [self ownSchema]];
  schema[@"description"] = [_unit length] == 0 ? _sentence
    : [NSString stringWithFormat: @"%@ In %@.", _sentence, _unit];
  if (_hasRange)
    {
      schema[@"minimum"] = @(_minimum);
      schema[@"maximum"] = @(_maximum);
    }
  if (_standard != nil)
    schema[@"default"] = _standard;
  return schema;
}

#pragma mark - Reading a value

- (id)inRange:(double)value error:(NSError **)error
{
  if (_hasRange && !(value >= _minimum - 1e-9 && value <= _maximum + 1e-9))
    VERefuse(@"%@ has to be from %@ to %@%@%@, not %@.", _name,
             VEAgentNumberText(_minimum, 4), VEAgentNumberText(_maximum, 4),
             [_unit length] > 0 ? @" " : @"", _unit ?: @"",
             VEAgentNumberText(value, 4));
  return @(value);
}

static BOOL IsNumber(id value)
{
  return [value isKindOfClass: [NSNumber class]] && !VEAgentIsBoolean(value)
    && isfinite([value doubleValue]);
}

- (NSNumber *)momentFrom:(id)value fps:(double)fps error:(NSError **)error
{
  double seconds = NAN;
  if (IsNumber(value))
    seconds = [value doubleValue];
  else if ([value isKindOfClass: [NSString class]]
           && [[value componentsSeparatedByString: @":"] count] == 4)
    {
      seconds = [VETimecode secondsFromString: value fps: fps];
      if (seconds < 0.0)
        seconds = NAN;
    }
  if (isnan(seconds))
    VERefuse(@"%@ has to be seconds of the film such as 12.5, or a timecode "
             @"HH:MM:SS:FF such as \"00:00:12:10\", not %@.", _name,
             Shown(value));
  if (seconds < 0.0)
    VERefuse(@"%@ cannot be before the film begins at 0, and is %@.", _name,
             VEAgentNumberText(seconds, 4));
  return @(seconds);
}

- (NSArray *)textsFrom:(id)value error:(NSError **)error
{
  NSArray *list = [value isKindOfClass: [NSString class]] ? @[ value ] : value;
  BOOL good = [list isKindOfClass: [NSArray class]] && [list count] > 0;
  for (id item in good ? list : @[])
    good = good && [item isKindOfClass: [NSString class]]
      && [item length] > 0;
  if (!good)
    VERefuse(@"%@ has to be a list of ids, not %@.", _name, Shown(value));
  if ([[NSSet setWithArray: list] count] != [list count])
    VERefuse(@"%@ names the same id twice.", _name);
  return list;
}

- (NSValue *)areaFrom:(id)value error:(NSError **)error
{
  BOOL good = [value isKindOfClass: [NSDictionary class]]
    && [value count] == 4;
  double numbers[4] = { 0, 0, 0, 0 };
  int i = 0;
  for (NSString *side in @[ @"x", @"y", @"width", @"height" ])
    {
      id number = good ? value[side] : nil;
      good = good && IsNumber(number);
      numbers[i++] = good ? [number doubleValue] : 0.0;
    }
  if (!good)
    VERefuse(@"%@ has to be {\"x\", \"y\", \"width\", \"height\"} as parts of "
             @"the frame from its top left, such as {\"x\": 0.5, \"y\": 0, "
             @"\"width\": 0.5, \"height\": 0.5}, not %@.", _name, Shown(value));
  if (numbers[0] < 0.0 || numbers[1] < 0.0 || numbers[2] <= 0.0
      || numbers[3] <= 0.0 || numbers[0] + numbers[2] > 1.0 + 1e-6
      || numbers[1] + numbers[3] > 1.0 + 1e-6)
    VERefuse(@"%@ has to lie inside the frame, which goes from 0 to 1 in both "
             @"directions, and be larger than nothing, not %@.", _name,
             Shown(value));
  return [NSValue valueWithRect:
    NSMakeRect(numbers[0], numbers[1], numbers[2], numbers[3])];
}

- (NSArray *)rangesFrom:(id)value fps:(double)fps error:(NSError **)error
{
  if (![value isKindOfClass: [NSArray class]] || [value count] == 0)
    VERefuse(@"%@ has to be a list of [from, to] in seconds of the film, not "
             @"%@.", _name, Shown(value));
  NSMutableArray *ranges = [NSMutableArray array];
  double last = -1.0;
  for (id range in value)
    {
      if (![range isKindOfClass: [NSArray class]] || [range count] != 2)
        VERefuse(@"%@ has to be a list of [from, to], and has %@ in it.",
                 _name, Shown(range));
      NSNumber *from = [self momentFrom: range[0] fps: fps error: error];
      NSNumber *to = from == nil ? nil
        : [self momentFrom: range[1] fps: fps error: error];
      if (to == nil)
        return nil;
      if ([to doubleValue] <= [from doubleValue])
        VERefuse(@"%@ has a range that ends before it begins: %@.", _name,
                 Shown(range));
      if ([from doubleValue] < last)
        VERefuse(@"%@ has to be in the order of the film and apart from each "
                 @"other; %@ is not.", _name, Shown(range));
      last = [to doubleValue];
      [ranges addObject: @[ from, to ]];
    }
  return ranges;
}

- (NSArray *)recordsFrom:(id)value fps:(double)fps error:(NSError **)error
{
  if (![value isKindOfClass: [NSArray class]])
    VERefuse(@"%@ has to be a list, not %@.", _name, Shown(value));
  NSMutableArray *records = [NSMutableArray array];
  for (id record in value)
    {
      NSError *problem = nil;
      NSDictionary *read = [VEAgentParameter readValues: record of: _fields
                                                    fps: fps error: &problem];
      if (read == nil)
        VERefuse(@"%@, number %lu: %@", _name,
                 (unsigned long)[records count] + 1,
                 [problem localizedDescription]);
      [records addObject: read];
    }
  return records;
}

- (id)read:(id)value fps:(double)fps error:(NSError **)error
{
  switch (_type)
    {
      case VEAgentClip:
      case VEAgentTrack:
      case VEAgentMarker:
      case VEAgentSubtitle:
        if (![value isKindOfClass: [NSString class]] || [value length] == 0)
          VERefuse(@"%@ has to be an id, not %@.", _name, Shown(value));
        return value;
      case VEAgentName:
        if (![value isKindOfClass: [NSString class]]
            || [value rangeOfString: @"^[A-Za-z][A-Za-z0-9_-]{0,39}$"
                            options: NSRegularExpressionSearch].location
                 == NSNotFound)
          VERefuse(@"%@ has to be a name of letters and digits such as "
                   @"\"intro\", not %@.", _name, Shown(value));
        return value;
      case VEAgentText:
        if (![value isKindOfClass: [NSString class]])
          VERefuse(@"%@ has to be a text, not %@.", _name, Shown(value));
        if ([value length] > 5000)
          VERefuse(@"%@ can have 5000 characters and has %lu.", _name,
                   (unsigned long)[value length]);
        return value;
      case VEAgentClips:
      case VEAgentAssets:
      case VEAgentMarkers:
      case VEAgentSubtitles:
        return [self textsFrom: value error: error];
      case VEAgentMoment:
        return [self momentFrom: value fps: fps error: error];
      case VEAgentNumber:
        if (!IsNumber(value))
          VERefuse(@"%@ has to be a number, not %@.", _name, Shown(value));
        return [self inRange: [value doubleValue] error: error];
      case VEAgentInteger:
        if (!IsNumber(value) || [value doubleValue] != floor([value doubleValue]))
          VERefuse(@"%@ has to be a whole number, not %@.", _name,
                   Shown(value));
        return [self inRange: [value doubleValue] error: error];
      case VEAgentIntegers:
        if (![value isKindOfClass: [NSArray class]] || [value count] == 0)
          VERefuse(@"%@ has to be a list of whole numbers, not %@.", _name,
                   Shown(value));
        for (id item in value)
          if (!IsNumber(item) || [item doubleValue] != floor([item doubleValue]))
            VERefuse(@"%@ has to be a list of whole numbers and has %@ in it.",
                     _name, Shown(item));
          else if ([self inRange: [item doubleValue] error: error] == nil)
            return nil;
        return value;
      case VEAgentFlag:
        if (!VEAgentIsBoolean(value))
          VERefuse(@"%@ has to be true or false, not %@.", _name,
                   Shown(value));
        return value;
      case VEAgentChoice:
        if (![value isKindOfClass: [NSString class]]
            || ![_choices containsObject: value])
          VERefuse(@"%@ has to be one of %@, not %@.", _name, Joined(_choices),
                   Shown(value));
        return value;
      case VEAgentColor:
        if (![value isKindOfClass: [NSString class]]
            || [value rangeOfString: @"^#[0-9A-Fa-f]{6}$"
                            options: NSRegularExpressionSearch].location
                 == NSNotFound)
          VERefuse(@"%@ has to be a color such as \"#FFCC00\", not %@.", _name,
                   Shown(value));
        return [value uppercaseString];
      case VEAgentArea:
        return [self areaFrom: value error: error];
      case VEAgentRanges:
        return [self rangesFrom: value fps: fps error: error];
      case VEAgentNumbers:
        if (![value isKindOfClass: [NSDictionary class]] || [value count] == 0)
          VERefuse(@"%@ has to be an object with a number for each name, not "
                   @"%@.", _name, Shown(value));
        for (NSString *key in value)
          if (!IsNumber(value[key]))
            VERefuse(@"%@ has to have a number for \"%@\", not %@.", _name,
                     key, Shown(value[key]));
        return value;
      case VEAgentRecords:
        return [self recordsFrom: value fps: fps error: error];
    }
  return nil;
}

+ (NSDictionary *)readValues:(id)values of:(NSArray<VEAgentParameter *> *)all
                         fps:(double)fps error:(NSError **)error
{
  if (![values isKindOfClass: [NSDictionary class]])
    VERefuse(@"This has to be an object, not %@.", Shown(values));
  NSMutableDictionary *read = [NSMutableDictionary dictionary];
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  for (VEAgentParameter *parameter in all)
    [names addObject: parameter->_name];
  for (NSString *name in values)
    if (![names containsObject: name])
      VERefuse(@"There is no parameter \"%@\". There %@ %@.", name,
               [names count] == 1 ? @"is only" : @"are", Joined(names));
  for (VEAgentParameter *parameter in all)
    {
      id value = values[parameter->_name];
      if (value == nil && parameter->_isNeeded)
        VERefuse(@"%@ is missing. %@", parameter->_name,
                 parameter->_sentence);
      if (value == nil)
        continue;
      id good = [parameter read: value fps: fps error: error];
      if (good == nil)
        return nil;
      read[parameter->_name] = good;
    }
  return read;
}

@end

VEAgentParameter *VEParameter(NSString *name, VEAgentType type,
                              NSString *sentence)
{
  VEAgentParameter *parameter = [[VEAgentParameter new] autorelease];
  parameter->_name = [name copy];
  parameter->_type = type;
  parameter->_sentence = [sentence copy];
  return parameter;
}

#pragma mark - Operations

@implementation VEAgentOperation
{
@public
  NSString *_name;
  NSString *_sentence;
  NSArray<VEAgentParameter *> *_parameters;
  VEAgentBuilder _builder;
  BOOL _makesSomething;
}

@synthesize name = _name;
@synthesize parameters = _parameters;
@synthesize builder = _builder;
@synthesize makesSomething = _makesSomething;

- (void)dealloc
{
  [_name release];
  [_sentence release];
  [_parameters release];
  [_builder release];
  [super dealloc];
}

- (NSDictionary *)entry
{
  NSMutableDictionary *parameters = [NSMutableDictionary dictionary];
  NSMutableArray<NSString *> *needed = [NSMutableArray array];
  for (VEAgentParameter *parameter in _parameters)
    {
      parameters[parameter.name] = [parameter schema];
      if (parameter.isNeeded)
        [needed addObject: parameter.name];
    }
  return @{ @"op": _name, @"description": _sentence,
            @"parameters": parameters, @"required": needed };
}

@end

VEAgentOperation *VEOperation(NSString *name, NSString *sentence,
                              NSArray<VEAgentParameter *> *parameters,
                              VEAgentBuilder builder)
{
  VEAgentOperation *operation = [[VEAgentOperation new] autorelease];
  operation->_name = [name copy];
  operation->_sentence = [sentence copy];
  operation->_parameters = [parameters copy];
  operation->_builder = [builder copy];
  return operation;
}

VEAgentOperation *VEMakingOperation(NSString *name, NSString *sentence,
                                    NSArray<VEAgentParameter *> *parameters,
                                    VEAgentBuilder builder)
{
  VEAgentOperation *operation = VEOperation(name, sentence,
    [parameters arrayByAddingObject:
      VEParameter(kAs, VEAgentName, @"A name for what this makes. Later "
                  @"operations of the same request can use \"$name\" in place "
                  @"of its id.")], builder);
  operation->_makesSomething = YES;
  return operation;
}

#pragma mark - A request

@implementation VEAgentRun
{
  VEProject *_project;
  NSMutableDictionary<NSString *, NSArray<NSString *> *> *_names;
  NSMutableArray<VEAgentStep *> *_steps;
  NSMutableArray<NSString *> *_warnings;
  VETimeMap *_storyline;
  /* By the id of the clip: its map, its start and end in the
   * film and in its media. */
  NSMutableDictionary<NSString *, NSArray *> *_clipMaps;
}

@synthesize project = _project;
@synthesize steps = _steps;

- (instancetype)initWithProject:(VEProject *)project
{
  self = [super init];
  if (self != nil)
    {
      _project = [project retain];
      _names = [NSMutableDictionary new];
      _steps = [NSMutableArray new];
      _warnings = [NSMutableArray new];
      VETimeline *timeline = project.timeline;
      _storyline = [[VETimeMap alloc] initWithTrack: timeline.mainTrack];
      _clipMaps = [NSMutableDictionary new];
      NSSet *clipIDs = [NSSet setWithArray:
        [[timeline allClips] valueForKey: @"uniqueID"]];
      for (VEClip *clip in [timeline allClips])
        _clipMaps[clip.uniqueID] = @[ [[[VETimeMap alloc] initWithClip: clip
          inTimeline: timeline besides: clipIDs] autorelease], @(clip.timelineStart),
          @(clip.timelineEnd), @(clip.sourceIn), @(clip.sourceOut) ];
    }
  return self;
}

- (void)dealloc
{
  [_project release];
  [_names release];
  [_steps release];
  [_warnings release];
  [_storyline release];
  [_clipMaps release];
  [super dealloc];
}

- (NSArray *)mapOfClip:(VEClip *)clip
{
  NSArray *own = _clipMaps[clip.uniqueID];
  if (own != nil)
    {
      [own[0] update];
      return own;
    }
  for (NSString *clipID in [_clipMaps allKeys])
    {
      /* Only a clip that lost something has parts elsewhere. */
      NSArray *map = _clipMaps[clipID];
      VEClip *same = [_project.timeline clipWithID: clipID];
      if (same != nil && same.sourceIn <= [map[3] doubleValue]
          && same.sourceOut >= [map[4] doubleValue])
        continue;
      [map[0] update];
      if ([map[0] holdsClipWithID: clip.uniqueID])
        {
          /* Found at once the next time. */
          _clipMaps[clip.uniqueID] = map;
          return map;
        }
    }
  return nil;
}

static BOOL HasTimes(VEClip *clip, NSArray<NSNumber *> *times)
{
  for (NSNumber *time in times)
    if ([time doubleValue] < clip.timelineStart - 1e-6
        || [time doubleValue] > clip.timelineEnd + 1e-6)
      return NO;
  return YES;
}

- (VEClip *)partOfClip:(VEClip *)clip atTimes:(NSArray<NSNumber *> *)times
{
  if ([_steps count] == 0 || HasTimes(clip, times))
    return clip;
  VETimeMap *map = [self mapOfClip: clip][0];
  for (VEClip *other in [_project.timeline allClips])
    if ([map holdsClipWithID: other.uniqueID] && HasTimes(other, times))
      return other;
  return clip;
}

- (NSNumber *)timeNow:(double)time inClip:(VEClip *)clip
                named:(NSString *)name error:(NSError **)error
{
  VETimeMap *map = _storyline;
  /* Nothing has been changed yet. */
  if ([_steps count] == 0)
    return @(time);
  if (clip != nil)
    {
      NSArray *own = [self mapOfClip: clip];
      if (own == nil)
        return @(time);
      double start = [own[1] doubleValue], end = [own[2] doubleValue];
      if (time < start - 1e-6 || time > end + 1e-6)
        VERefuse(@"%@: %@ is not in the clip, which lasted from %@ to %@ in "
                 @"the film as it was read. The times of one request are "
                 @"those of the film before its first operation.", name,
                 VESeconds(time), VESeconds(start), VESeconds(end));
      map = own[0];
    }
  else
    [map update];
  /* Another film: nothing of the one that was read is left. */
  if (![map isUsable] || [map isGone])
    return @(time);
  BOOL cut = NO;
  double now = [map timeNow: time wasCut: &cut];
  if (cut)
    VERefuse(@"%@: %@ is not in the film any more, an operation before this "
             @"one took it out. The times of one request are those of the "
             @"film before its first operation.", name, VESeconds(time));
  return @(now);
}

- (void)warn:(NSString *)sentence
{
  if (![_warnings containsObject: sentence])
    [_warnings addObject: sentence];
}

- (NSArray<NSString *> *)warnings
{
  return _warnings;
}

- (void)end
{
  for (VEAgentStep *step in _steps)
    step.afterwards = nil;
  [_steps removeAllObjects];
}

- (BOOL)setIDs:(NSArray<NSString *> *)ids forName:(NSString *)name
{
  if (_names[name] != nil)
    return NO;
  _names[name] = ids;
  return YES;
}

- (NSArray<NSString *> *)idsForName:(NSString *)name
{
  return _names[name];
}

- (NSDictionary<NSString *, NSArray<NSString *> *> *)names
{
  return [[_names copy] autorelease];
}

@end

#pragma mark - One of its operations

@implementation VEAgentStep
{
  VEAgentOperation *_operation;
  VEAgentRun *_run;
  NSDictionary *_values;
  NSMutableDictionary *_facts;
  BOOL (^_afterwards)(NSError **);
  NSString *_text;
  NSArray<NSString *> *_clipsMade;
  NSArray<NSString *> *_markersMade;
  NSArray<NSString *> *_subtitlesMade;
  NSArray<NSString *> *_tracksMade;
  NSString *_rightPart;
  NSSet<NSString *> *_clipsBefore;
}

@synthesize operation = _operation;
@synthesize run = _run;
@synthesize facts = _facts;
@synthesize afterwards = _afterwards;
@synthesize text = _text;
@synthesize clipsMade = _clipsMade;
@synthesize rightPart = _rightPart;
@synthesize markersMade = _markersMade;
@synthesize subtitlesMade = _subtitlesMade;
@synthesize tracksMade = _tracksMade;

- (instancetype)initWithOperation:(VEAgentOperation *)operation
                           values:(NSDictionary *)values
                              run:(VEAgentRun *)run
                            error:(NSError **)error
{
  self = [super init];
  if (self == nil)
    return nil;
  _operation = [operation retain];
  _run = [run retain];
  _facts = [NSMutableDictionary new];
  _values = [[VEAgentParameter readValues: values of: operation.parameters
                                      fps: run.project.settings.fps
                                    error: error] retain];
  if (_values == nil)
    {
      [self release];
      return nil;
    }
  if (![self findTimes: error])
    {
      [self release];
      return nil;
    }
  _clipsBefore = [[self clipIDs] retain];
  return self;
}

/* Every time of the film that was given, as a time of the film that the
 * operations before have made of it. */
- (BOOL)findTimes:(NSError **)error
{
  NSMutableDictionary *values =
    [NSMutableDictionary dictionaryWithDictionary: _values];
  VEClip *clip = nil;
  for (VEAgentParameter *parameter in _operation.parameters)
    if (parameter.type == VEAgentClip
        && [parameter.name isEqualToString: @"clip"])
      {
        clip = [self clip: @"clip" error: error];
        if (clip == nil)
          return NO;
      }
  NSMutableArray<NSNumber *> *times = [NSMutableArray array];
  for (VEAgentParameter *parameter in _operation.parameters)
    {
      NSString *name = parameter.name;
      if (values[name] == nil)
        continue;
      id found = [self find: values[name] of: parameter inClip: clip
                      times: times error: error];
      if (found == nil)
        return NO;
      values[name] = found;
    }
  /* What was given stays as it is, "$name" has a meaning of its own. */
  VEClip *part = clip == nil || [times count] == 0 ? clip
    : [_run partOfClip: clip atTimes: times];
  if (part != clip)
    values[@"clip"] = part.uniqueID;
  [_values release];
  _values = [values copy];
  return YES;
}

- (id)find:(id)value of:(VEAgentParameter *)parameter inClip:(VEClip *)clip
     times:(NSMutableArray<NSNumber *> *)times error:(NSError **)error
{
  NSNumber *(^now)(NSNumber *) = ^NSNumber *(NSNumber *time) {
    NSNumber *found = [_run timeNow: [time doubleValue] inClip: clip
                              named: parameter.name error: error];
    if (found != nil)
      [times addObject: found];
    return found;
  };
  if (parameter.type == VEAgentMoment)
    return now(value);
  NSMutableArray *found = [NSMutableArray array];
  if (parameter.type == VEAgentRanges)
    {
      for (NSArray<NSNumber *> *range in value)
        {
          NSNumber *from = now(range[0]);
          NSNumber *to = from == nil ? nil : now(range[1]);
          if (to == nil)
            return nil;
          [found addObject: @[ from, to ]];
        }
      return found;
    }
  if (parameter.type != VEAgentRecords)
    return value;
  for (NSDictionary *record in value)
    {
      NSMutableDictionary *changed =
        [NSMutableDictionary dictionaryWithDictionary: record];
      for (VEAgentParameter *field in parameter->_fields)
        if (record[field.name] != nil)
          {
            id time = [self find: record[field.name] of: field inClip: clip
                           times: times error: error];
            if (time == nil)
              return nil;
            changed[field.name] = time;
          }
      [found addObject: changed];
    }
  return found;
}

- (void)dealloc
{
  [_operation release];
  [_run release];
  [_values release];
  [_facts release];
  [_afterwards release];
  [_text release];
  [_clipsMade release];
  [_markersMade release];
  [_subtitlesMade release];
  [_tracksMade release];
  [_rightPart release];
  [_clipsBefore release];
  [super dealloc];
}

- (VEProject *)project
{
  return _run.project;
}

- (VETimeline *)timeline
{
  return _run.project.timeline;
}

- (NSSize)frameSize
{
  VEProjectSettings *settings = _run.project.settings;
  return NSMakeSize(settings.width, settings.height);
}

#pragma mark - Values

- (BOOL)has:(NSString *)name
{
  return _values[name] != nil;
}

- (id)value:(NSString *)name
{
  if (_values[name] != nil)
    return _values[name];
  for (VEAgentParameter *parameter in _operation.parameters)
    if ([parameter.name isEqualToString: name])
      return parameter->_standard;
  [NSException raise: NSInternalInconsistencyException
              format: @"%@ has no parameter %@", _operation.name, name];
  return nil;
}

- (double)number:(NSString *)name
{
  return [[self value: name] doubleValue];
}

- (NSInteger)integer:(NSString *)name
{
  return [[self value: name] integerValue];
}

- (BOOL)flag:(NSString *)name
{
  return [[self value: name] boolValue];
}

- (NSString *)string:(NSString *)name
{
  return [self value: name];
}

- (NSRect)area:(NSString *)name
{
  return [[self value: name] rectValue];
}

- (NSArray *)list:(NSString *)name
{
  return [self value: name];
}

- (NSDictionary<NSString *, NSNumber *> *)numbers:(NSString *)name
{
  return [self value: name];
}

#pragma mark - What is in the film

/* "clips.2" is the second of several. */
- (NSArray<NSString *> *)idsForName:(NSString *)name
{
  NSArray<NSString *> *all = [_run idsForName: name];
  NSRange dot = [name rangeOfString: @"." options: NSBackwardsSearch];
  if (all != nil || dot.location == NSNotFound)
    return all;
  all = [_run idsForName: [name substringToIndex: dot.location]];
  NSInteger place = [[name substringFromIndex: NSMaxRange(dot)] integerValue];
  return place >= 1 && place <= (NSInteger)[all count]
    ? @[ all[place - 1] ] : nil;
}

/* The ids with every $name replaced by what it stands for. */
- (NSArray<NSString *> *)idsFrom:(NSArray<NSString *> *)given
                           error:(NSError **)error
{
  NSMutableArray<NSString *> *ids = [NSMutableArray array];
  for (NSString *one in given)
    {
      if (![one hasPrefix: @"$"])
        {
          [ids addObject: one];
          continue;
        }
      NSArray<NSString *> *made =
        [self idsForName: [one substringFromIndex: 1]];
      if (made == nil)
        {
          NSArray *names = [[[_run names] allKeys]
            sortedArrayUsingSelector: @selector(compare:)];
          VERefuse(@"No operation before this one has made %@. %@", one,
            [names count] == 0
              ? @"Give an operation a name with \"as\" first."
              : [NSString stringWithFormat: @"There is $%@.",
                          [names componentsJoinedByString: @", $"]]);
        }
      [ids addObjectsFromArray: made];
    }
  return ids;
}

- (NSArray *)things:(NSString *)name what:(NSString *)what
              error:(NSError **)error
             lookUp:(id (^)(NSString *uniqueID))lookUp
{
  id value = _values[name];
  NSArray<NSString *> *ids = [self idsFrom:
    [value isKindOfClass: [NSString class]] ? @[ value ] : value ?: @[]
                                     error: error];
  if (ids == nil)
    return nil;
  NSMutableArray *things = [NSMutableArray array];
  for (NSString *uniqueID in ids)
    {
      id thing = lookUp(uniqueID);
      if (thing == nil)
        VERefuse(@"%@: there is no %@ with the id \"%@\" in the film (any "
                 @"more).", name, what, uniqueID);
      if ([things containsObject: thing])
        VERefuse(@"%@ names the same %@ twice.", name, what);
      [things addObject: thing];
    }
  return things;
}

- (NSArray<VEClip *> *)clips:(NSString *)name error:(NSError **)error
{
  return [self things: name what: @"clip" error: error
               lookUp: ^id (NSString *uniqueID) {
    return [self.timeline clipWithID: uniqueID];
  }];
}

- (VEClip *)clip:(NSString *)name error:(NSError **)error
{
  NSArray<VEClip *> *clips = [self clips: name error: error];
  if ([clips count] > 1)
    VERefuse(@"%@ has to be one clip, and %@ stands for %lu.", name,
             _values[name], (unsigned long)[clips count]);
  return [clips firstObject];
}

- (VETrack *)track:(NSString *)name error:(NSError **)error
{
  NSString *given = _values[name];
  for (VETrack *track in self.timeline.tracks)
    if ([[self.timeline nameForTrack: track] isEqualToString: given])
      return track;
  NSError *problem = nil;
  NSArray *tracks = [self things: name what: @"track" error: &problem
                          lookUp: ^id (NSString *uniqueID) {
    return [self.timeline trackWithID: uniqueID];
  }];
  if ([tracks count] == 1)
    return tracks[0];
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  for (VETrack *track in [self.timeline tracksInDisplayOrder])
    [names addObject: [self.timeline nameForTrack: track]];
  VERefuse(@"%@ has to be one of the tracks %@, not %@.", name, Joined(names),
           Shown(given));
}

- (NSArray<VEMediaAsset *> *)assets:(NSString *)name error:(NSError **)error
{
  NSMutableArray *assets = [NSMutableArray array];
  for (NSString *uniqueID in _values[name])
    {
      VEMediaAsset *asset = [self.project assetWithID: uniqueID];
      if (asset == nil)
        VERefuse(@"%@: there is no media with the id \"%@\" in the library.",
                 name, uniqueID);
      [assets addObject: asset];
    }
  return assets;
}

- (NSArray<VETimelineMarker *> *)markers:(NSString *)name
                                   error:(NSError **)error
{
  return [self things: name what: @"marker" error: error
               lookUp: ^id (NSString *uniqueID) {
    return [self.timeline markerWithID: uniqueID];
  }];
}

- (NSArray<VESubtitle *> *)subtitles:(NSString *)name error:(NSError **)error
{
  return [self things: name what: @"subtitle" error: error
               lookUp: ^id (NSString *uniqueID) {
    for (VESubtitle *subtitle in self.project.subtitles)
      if ([subtitle.uniqueID isEqualToString: uniqueID])
        return subtitle;
    return nil;
  }];
}

#pragma mark - Changing clips

- (NSSet<NSString *> *)clipIDs
{
  NSMutableSet *ids = [NSMutableSet set];
  for (VEClip *clip in [self.timeline allClips])
    [ids addObject: clip.uniqueID];
  return ids;
}

- (NSArray<NSString *> *)clipsSinceThen
{
  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (VEClip *clip in [self.timeline allClips])
    if (![_clipsBefore containsObject: clip.uniqueID])
      [clips addObject: clip];
  [clips sortUsingDescriptors: @[ [[[NSSortDescriptor alloc]
    initWithKey: @"timelineStart" ascending: YES] autorelease] ]];
  return [clips valueForKey: @"uniqueID"];
}

- (VECommand *)changeClips:(NSArray<VEClip *> *)clips
                      name:(NSString *)name
                  mutation:(void (^)(VEClip *clip))mutation
{
  return [VEFilmEdits commandToChangeClips: clips inProject: self.project
                                      name: name mutation: mutation];
}

- (BOOL)checkMoving:(NSArray<VEClip *> *)clips error:(NSError **)error
{
  for (VEClip *clip in clips)
    if ([self.project isStill: clip])
      VERefuse(@"%@ is a title, a photo or a held picture. It has no speed "
               @"and no direction; its length is set with trimClip.",
               [self placeOfClip: clip]);
  return YES;
}

- (BOOL)checkPicture:(NSArray<VEClip *> *)clips error:(NSError **)error
{
  for (VEClip *clip in clips)
    if (![self.project hasPicture: clip])
      VERefuse(@"%@ is sound and has no picture.", [self placeOfClip: clip]);
  return YES;
}

- (BOOL)checkSound:(NSArray<VEClip *> *)clips error:(NSError **)error
{
  for (VEClip *clip in clips)
    if (![self.project hasSound: clip])
      VERefuse(@"%@ has no sound.", [self placeOfClip: clip]);
  return YES;
}

#pragma mark - The answer

- (void)sayOfClips:(NSArray<VEClip *> *)clips one:(NSString *)one
              many:(NSString *)many
{
  NSString *place = [self placeOfClips: clips];
  self.text = [NSString stringWithFormat: @"%@%@ %@",
    [[place substringToIndex: 1] uppercaseString],
    [place substringFromIndex: 1], [clips count] == 1 ? one : many];
}

- (NSString *)placeOfClip:(VEClip *)clip
{
  VETrack *track = [self.timeline trackContainingClipID: clip.uniqueID];
  return [NSString stringWithFormat: @"the clip at %@ on %@",
                   VESeconds(clip.timelineStart),
                   [self.timeline nameForTrack: track]];
}

- (NSString *)placeOfClips:(NSArray<VEClip *> *)clips
{
  return [clips count] == 1 ? [self placeOfClip: clips[0]]
                            : VECount([clips count], @"clip");
}

- (BOOL)checkRoomOfClips:(NSArray<VEClip *> *)clips error:(NSError **)error
{
  VETimeline *timeline = self.timeline;
  for (VEClip *clip in clips)
    {
      VETrack *track = [timeline trackContainingClipID: clip.uniqueID];
      if (track == nil || track == timeline.mainTrack)
        continue;
      for (VEClip *other in track.clips)
        if (other != clip && other.timelineStart < clip.timelineEnd - 1e-6
            && other.timelineEnd > clip.timelineStart + 1e-6)
          VERefuse(@"%@ would lie from %@ to %@, where another clip lies from "
                   @"%@ to %@. Choose another time or track, or shorten one of "
                   @"them.", [timeline nameForTrack: track],
                   VESeconds(clip.timelineStart), VESeconds(clip.timelineEnd),
                   VESeconds(other.timelineStart),
                   VESeconds(other.timelineEnd));
    }
  return YES;
}

- (NSDictionary *)newClipWithID:(NSString *)clipID
{
  VEClip *clip = [self.timeline clipWithID: clipID];
  return @{ @"id": clipID,
            @"track": [self.timeline nameForTrack:
                        [self.timeline trackContainingClipID: clipID]],
            @"start": VEAgentRounded(clip.timelineStart, 3),
            @"end": VEAgentRounded(clip.timelineEnd, 3) };
}

- (void)answer:(NSMutableDictionary *)answer
      hasClips:(NSArray<NSString *> *)clipIDs forKey:(NSString *)key
{
  NSMutableArray *clips = [NSMutableArray array];
  for (NSString *clipID in clipIDs)
    [clips addObject: [self newClipWithID: clipID]];
  if ([clips count] > 0)
    answer[key] = clips;
}

- (BOOL)takeName:(NSString *)name ids:(NSArray<NSString *> *)ids
           error:(NSError **)error
{
  if ([_run setIDs: ids forName: name])
    return YES;
  VERefuse(@"The name \"%@\" is taken by an operation before. Give this one "
           @"another name with \"as\".", name);
}

- (NSDictionary *)finishWithError:(NSError **)error
{
  if (_afterwards != nil && !_afterwards(error))
    return nil;
  NSString *name = _values[kAs];
  NSArray<NSString *> *made = _clipsMade ?: _markersMade ?: _subtitlesMade
    ?: _tracksMade;
  if (_rightPart != nil)
    {
      /* A part of "$intro" is "$intro.right", without another name. */
      NSString *cut = _values[@"clip"];
      NSString *whole = name
        ?: [cut hasPrefix: @"$"] ? [cut substringFromIndex: 1] : nil;
      if (whole != nil
          && ![self takeName: [whole stringByAppendingString: @".right"]
                         ids: @[ _rightPart ] error: error])
        return nil;
      made = [self things: @"clip" what: @"clip" error: error
                   lookUp: ^id (NSString *uniqueID) { return uniqueID; }];
    }
  if (name != nil && ![self takeName: name ids: made error: error])
    return nil;

  if (_text == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"%@ does not say what it changed", _operation.name];
  NSMutableDictionary *answer =
    [NSMutableDictionary dictionaryWithDictionary: _facts];
  answer[@"op"] = _operation.name;
  answer[@"text"] = _text;
  NSMutableArray<NSString *> *others =
    [NSMutableArray arrayWithArray: [self clipsSinceThen]];
  [others removeObjectsInArray: _clipsMade ?: @[]];
  [self answer: answer hasClips: _clipsMade forKey: @"newClips"];
  /* What was cut off to make room. */
  [self answer: answer hasClips: others forKey: @"partsBehindCuts"];
  if ([_markersMade count] > 0)
    answer[@"newMarkers"] = _markersMade;
  if ([_subtitlesMade count] > 0)
    answer[@"newSubtitles"] = _subtitlesMade;
  if ([_tracksMade count] > 0)
    answer[@"newTracks"] = _tracksMade;
  return answer;
}

@end
