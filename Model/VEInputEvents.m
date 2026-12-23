/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEInputEvents.h"

static NSString * const kHeader = @"VideoEdit-Events 1";

/* How long a caption stays after its key was pressed for the last time. */
static const double kCaptionSeconds = 1.5;
/* Two shortcuts closer together than this are one caption. */
static const double kTooQuickToRead = 0.35;

/* Keys that have a name rather than a letter, and the symbol for each. Not
 * the arrows of the numeric keypad: the same keys type digits. */
static NSDictionary<NSString *, NSString *> *NamedKeys(void)
{
  static NSDictionary *names = nil;
  if (names == nil)
    names = [@{
      @"Return": @"\u21B5", @"KP_Enter": @"\u2324",
      @"Tab": @"\u21E5", @"ISO_Left_Tab": @"\u21E5",
      @"Escape": @"\u238B",
      @"BackSpace": @"\u232B", @"Delete": @"\u2326",
      @"Left": @"\u2190", @"Up": @"\u2191",
      @"Right": @"\u2192", @"Down": @"\u2193",
      @"Home": @"\u2196", @"End": @"\u2198",
      @"Prior": @"\u21DE", @"Next": @"\u21DF",
      @"Print": @"Print", @"Pause": @"Pause",
      @"Insert": @"Insert", @"Menu": @"Menu", @"Help": @"Help"
    } retain];
  return names;
}

/* What a key that types something types. */
static NSString *TypedCharacter(NSString *key)
{
  static NSDictionary *signs = nil;
  if (signs == nil)
    signs = [@{
      @"space": @"\u2423", @"plus": @"+", @"minus": @"-", @"equal": @"=",
      @"comma": @",", @"period": @".", @"slash": @"/", @"backslash": @"\\",
      @"semicolon": @";", @"apostrophe": @"'", @"grave": @"`",
      @"bracketleft": @"[", @"bracketright": @"]", @"less": @"<",
      @"greater": @">", @"numbersign": @"#", @"asterisk": @"*",
      @"question": @"?", @"exclam": @"!", @"quotedbl": @"\"",
      @"dollar": @"$", @"percent": @"%", @"ampersand": @"&",
      @"parenleft": @"(", @"parenright": @")", @"at": @"@",
      @"underscore": @"_", @"colon": @":", @"asciicircum": @"^",
      @"asciitilde": @"~", @"bar": @"|", @"braceleft": @"{",
      @"braceright": @"}", @"dead_circumflex": @"^", @"dead_acute": @"\u00B4",
      @"dead_grave": @"`", @"dead_tilde": @"~", @"section": @"\u00A7",
      @"adiaeresis": @"\u00C4", @"odiaeresis": @"\u00D6",
      @"udiaeresis": @"\u00DC", @"ssharp": @"\u00DF",
      @"KP_Add": @"+", @"KP_Subtract": @"-", @"KP_Multiply": @"*",
      @"KP_Divide": @"/", @"KP_Decimal": @".", @"KP_Separator": @","
    } retain];
  if ([key length] == 1)
    return [key uppercaseString];
  if ([key hasPrefix: @"KP_"] && [key length] == 4)
    return [key substringFromIndex: 3];
  return signs[key];
}

static BOOL IsFunctionKey(NSString *key)
{
  return [key length] >= 2 && [key length] <= 3
    && [key characterAtIndex: 0] == 'F'
    && [[key substringFromIndex: 1] intValue] > 0;
}

@implementation VEInputEvent

@synthesize kind = _kind;
@synthesize time = _time;
@synthesize modifiers = _modifiers;
@synthesize key = _key;
@synthesize x = _x;
@synthesize y = _y;
@synthesize button = _button;

- (void)dealloc
{
  [_key release];
  [super dealloc];
}

+ (BOOL)mayRecordKey:(NSString *)key modifiers:(VEKeyModifiers)modifiers
{
  if (NamedKeys()[key] != nil || IsFunctionKey(key))
    return YES;
  /* Known letters and signs only: anything else is something we do not
   * understand and leave alone. */
  return TypedCharacter(key) != nil
    && (modifiers & ~VEKeyModifierShift) != 0;
}

+ (NSString *)notationForKey:(NSString *)key
                   modifiers:(VEKeyModifiers)modifiers
{
  NSMutableString *text = [NSMutableString string];
  if (modifiers & VEKeyModifierControl)
    [text appendString: @"\u2303"];
  if (modifiers & VEKeyModifierOption)
    [text appendString: @"\u2325"];
  if (modifiers & VEKeyModifierShift)
    [text appendString: @"\u21E7"];
  if (modifiers & VEKeyModifierCommand)
    [text appendString: @"\u2318"];
  [text appendString: NamedKeys()[key] ?: TypedCharacter(key) ?: key];
  return text;
}

- (NSString *)line
{
  if (_kind == VEInputEventClick)
    return [NSString stringWithFormat: @"%.3f click %lu %d %.0f %.0f",
                     _time, (unsigned long)_modifiers, _button, _x, _y];
  return [NSString stringWithFormat: @"%.3f key %lu %@", _time,
                   (unsigned long)_modifiers, _key];
}

+ (instancetype)eventFromLine:(NSString *)line
{
  NSArray<NSString *> *fields = [line componentsSeparatedByString: @" "];
  if ([fields count] < 4)
    return nil;
  VEInputEvent *event = [[[self alloc] init] autorelease];
  event.time = [fields[0] doubleValue];
  event.modifiers = (VEKeyModifiers)[fields[2] integerValue];
  if ([fields[1] isEqualToString: @"key"])
    {
      event.key = fields[3];
      return event;
    }
  if (![fields[1] isEqualToString: @"click"] || [fields count] < 6)
    return nil;
  event.kind = VEInputEventClick;
  event.button = [fields[3] intValue];
  event.x = [fields[4] doubleValue];
  event.y = [fields[5] doubleValue];
  return event;
}

/* What the caption says; nil for a click that nothing was held at. */
- (NSString *)captionText
{
  if (_kind == VEInputEventKey)
    return [VEInputEvent notationForKey: _key modifiers: _modifiers];
  if (_modifiers == 0)
    return nil;
  return [NSString stringWithFormat: @"%@ %@",
    [VEInputEvent notationForKey: @"" modifiers: _modifiers],
    _button == 3 ? _(@"Right Click") : _(@"Click")];
}

@end

@implementation VEKeyCaption

@synthesize text = _text;
@synthesize start = _start;
@synthesize end = _end;

- (void)dealloc
{
  [_text release];
  [super dealloc];
}

@end

@implementation VEInputEvents

@synthesize events = _events;
@synthesize pictureSize = _pictureSize;

- (instancetype)initWithEvents:(NSArray<VEInputEvent *> *)events
                   pictureSize:(NSSize)size
{
  self = [super init];
  if (self != nil)
    {
      _events = [events copy];
      _pictureSize = size;
    }
  return self;
}

- (void)dealloc
{
  [_events release];
  [super dealloc];
}

+ (NSString *)pathForRecording:(NSString *)picturePath
{
  return [[picturePath stringByDeletingPathExtension]
           stringByAppendingPathExtension: @"events"];
}

+ (NSString *)headerForPictureSize:(NSSize)size
{
  return [NSString stringWithFormat: @"%@ %.0f %.0f", kHeader,
                   size.width, size.height];
}

+ (instancetype)eventsWithContentsOfFile:(NSString *)path
{
  NSArray<NSString *> *lines =
    [[NSString stringWithContentsOfFile: path
                               encoding: NSUTF8StringEncoding
                                  error: NULL]
      componentsSeparatedByString: @"\n"];
  NSArray<NSString *> *header =
    [[lines firstObject] componentsSeparatedByString: @" "];
  if (![[lines firstObject] hasPrefix: kHeader] || [header count] < 4)
    return nil;
  NSMutableArray<VEInputEvent *> *events = [NSMutableArray array];
  for (NSString *line in lines)
    {
      VEInputEvent *event = line == lines[0]
        ? nil : [VEInputEvent eventFromLine: line];
      if (event != nil)
        [events addObject: event];
    }
  return [[[self alloc]
    initWithEvents: events
       pictureSize: NSMakeSize([header[2] doubleValue],
                               [header[3] doubleValue])] autorelease];
}

+ (BOOL)convertLiveFile:(NSString *)live
                 toFile:(NSString *)path
                 starts:(NSArray<NSNumber *> *)starts
                lengths:(NSArray<NSNumber *> *)lengths
{
  VEInputEvents *recorded = [self eventsWithContentsOfFile: live];
  if (recorded == nil)
    return NO;
  NSMutableArray<NSString *> *lines = [NSMutableArray arrayWithObject:
    [self headerForPictureSize: recorded.pictureSize]];
  for (VEInputEvent *event in recorded.events)
    {
      double before = 0.0;
      for (NSUInteger i = 0; i < [starts count]; i++)
        {
          double at = event.time - [starts[i] doubleValue];
          double length = [lengths[i] doubleValue];
          if (at >= 0.0 && at < length)
            {
              event.time = before + at;
              [lines addObject: [event line]];
              break;
            }
          before += length;
        }
    }
  return [[[lines componentsJoinedByString: @"\n"]
            stringByAppendingString: @"\n"]
           writeToFile: path atomically: YES
              encoding: NSUTF8StringEncoding error: NULL];
}

- (NSArray<VEInputEvent *> *)clicks
{
  NSMutableArray *clicks = [NSMutableArray array];
  for (VEInputEvent *event in _events)
    if (event.kind == VEInputEventClick)
      [clicks addObject: event];
  return clicks;
}

- (NSArray<VEKeyCaption *> *)keyCaptions
{
  NSMutableArray<VEKeyCaption *> *captions = [NSMutableArray array];
  NSString *shown = nil;   // the last shortcut in the last caption
  NSString *before = @"";  // what stands before it there
  double last = -INFINITY;
  int count = 0;
  for (VEInputEvent *event in _events)
    {
      NSString *text = [event captionText];
      if (text == nil)
        continue;
      VEKeyCaption *caption = [captions lastObject];
      BOOL running = caption != nil && event.time < caption.end;
      if (running && [text isEqualToString: shown])
        count++;
      else
        {
          BOOL joins = running && event.time - last < kTooQuickToRead;
          before = joins ? [caption.text stringByAppendingString: @"  "]
                         : @"";
          if (!joins)
            {
              if (running)
                caption.end = event.time;
              caption = [[VEKeyCaption new] autorelease];
              caption.start = event.time;
              [captions addObject: caption];
            }
          count = 1;
          shown = text;
        }
      caption.text = count == 1
        ? [before stringByAppendingString: text]
        : [NSString stringWithFormat: @"%@%@ \u00D7%d", before, text, count];
      caption.end = event.time + kCaptionSeconds;
      last = event.time;
    }
  return captions;
}

@end
