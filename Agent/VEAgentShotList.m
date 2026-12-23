/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentShotList.h"

#import "VEAgentFootage.h"
#import "VEAgentReaderPrivate.h"
#import "VEClip+Keystrokes.h"

#include <math.h>

typedef NSArray<NSArray<NSNumber *> *> Ranges;

/* Less than this is not worth a line. */
static const double kLeastSure = 0.5;
/* A change that is only known to be within more seconds than this may be
 * movement as well as a cut. */
static const double kLeastExact = 1.0;
static const double kLeastIdle = 1.5;
/* Of a stretch that begins or ends in another clip. */
static const double kLeastPart = 0.2;
static const double kLeastStill = 3.0;
static const double kLeastSilentPicture = 5.0;
static const double kLeastSpeechOverStill = 4.0;
/* So many stretches of a sound are told for one clip, and so much of the
 * text of a title. */
static const NSUInteger kHeardRanges = 8;
static const NSUInteger kLettersOfTitle = 80;

/* Something that happens, as a line of the answer. */
@interface VEAgentHappening : NSObject
{
@public
  double from;
  NSString *text;
  /* How much is lost without it. */
  double weight;
}
@end

@implementation VEAgentHappening

- (void)dealloc
{
  [text release];
  [super dealloc];
}

@end

/* One entry of the list, before it is written. */
@interface VEAgentShot : NSObject
{
@public
  double from, to;
  NSMutableDictionary *entry;
  NSMutableArray<VEAgentHappening *> *happenings;
  NSUInteger leftOut;
}
@end

@implementation VEAgentShot

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      entry = [NSMutableDictionary new];
      happenings = [NSMutableArray new];
    }
  return self;
}

- (void)dealloc
{
  [entry release];
  [happenings release];
  [super dealloc];
}

@end

static NSString *Second (double time)
{
  return [NSString stringWithFormat: @"%.1f", time];
}

static NSString *Span (double from, double to)
{
  return [NSString stringWithFormat: @"%.1f-%.1f", from, to];
}

static double Length (Ranges *ranges)
{
  double sum = 0.0;
  for (NSArray<NSNumber *> *range in ranges)
    sum += [range[1] doubleValue] - [range[0] doubleValue];
  return sum;
}

static Ranges *Longer (Ranges *ranges, double least)
{
  NSMutableArray *long_ = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in ranges)
    if ([range[1] doubleValue] - [range[0] doubleValue] >= least)
      [long_ addObject: range];
  return long_;
}

static Ranges *PairsOf (NSArray<NSDictionary *> *entries)
{
  NSMutableArray *pairs = [NSMutableArray array];
  for (NSDictionary *entry in entries)
    if (entry[@"sure"] == nil || [entry[@"sure"] doubleValue] >= kLeastSure)
      [pairs addObject: @[ entry[@"from"], entry[@"to"] ]];
  return pairs;
}

/* The stills of a scan with only what it has really seen: where it had just a
 * glance, two pictures that are alike do not mean that nothing moved between
 * them. Where something moves by another list nothing stands still; the scan
 * tells the beginning of either only roughly. */
static NSArray<NSDictionary *> *StillsOf (NSDictionary *scan)
{
  Ranges *coarse = VEAgentUnion (scan[@"coarse"] ?: @[], 0.0);
  NSMutableArray *busy = [NSMutableArray array];
  for (NSString *list in @[ @"activity", @"typing", @"scrolling", @"camera" ])
    [busy addObjectsFromArray: PairsOf (scan[list])];
  Ranges *moving = VEAgentUnion (busy, 0.0);
  NSMutableArray *stills = [NSMutableArray array];
  for (NSDictionary *still in scan[@"stills"])
    {
      if (Length (VEAgentIntersection (coarse,
            @[ @[ still[@"from"], still[@"to"] ] ])) >= 0.01)
        continue;
      for (NSArray<NSNumber *> *rest in VEAgentComplement (moving,
             [still[@"from"] doubleValue], [still[@"to"] doubleValue]))
        {
          NSMutableDictionary *part =
            [NSMutableDictionary dictionaryWithDictionary: still];
          part[@"from"] = rest[0];
          part[@"to"] = rest[1];
          [stills addObject: part];
        }
    }
  return stills;
}

@implementation VEAgentShotList

+ (NSString *)wordsForArea:(NSArray<NSNumber *> *)area
{
  double width = [area[2] doubleValue], height = [area[3] doubleValue];
  if (width * height > 0.6)
    return @"nearly everywhere";
  double x = [area[0] doubleValue] + width / 2.0;
  double y = [area[1] doubleValue] + height / 2.0;
  NSString *across = x < 0.36 ? @"left" : x > 0.64 ? @"right" : @"";
  NSString *down = y < 0.36 ? @"upper" : y > 0.64 ? @"lower" : @"";
  if ([across length] == 0 && [down length] == 0)
    return @"center";
  if ([across length] == 0)
    return [down isEqualToString: @"upper"] ? @"top" : @"bottom";
  return [down length] == 0 ? across
    : [NSString stringWithFormat: @"%@ %@", down, across];
}

/* " at upper right [0.62,0.1,0.3,0.4]" */
static NSString *Place (NSDictionary *entry)
{
  NSArray<NSNumber *> *area = entry[@"area"];
  if (area == nil)
    return @"";
  return [NSString stringWithFormat: @" at %@ [%.2g,%.2g,%.2g,%.2g]",
    [VEAgentShotList wordsForArea: area],
    [area[0] doubleValue], [area[1] doubleValue],
    [area[2] doubleValue], [area[3] doubleValue]];
}

static void Add (VEAgentShot *shot, double from, double weight,
                 NSDictionary *entry, NSString *text)
{
  double sure = entry[@"sure"] == nil ? 1.0 : [entry[@"sure"] doubleValue];
  if (sure < kLeastSure)
    return;
  VEAgentHappening *happening = [[VEAgentHappening new] autorelease];
  happening->from = from;
  happening->weight = weight * sure;
  happening->text = [(sure < 0.7
    ? [text stringByAppendingString: @" (not sure)"] : text) copy];
  [shot->happenings addObject: happening];
}

/* Every entry of one list of a scan, with a sentence for each. */
static void AddList (VEAgentShot *shot, VEAgentFootage *footage,
                     NSDictionary *scan, NSString *list, double weight,
                     NSString *(^sentence)(NSDictionary *entry))
{
  for (NSDictionary *entry in [footage filmEntries: scan[list]])
    {
      double from = [entry[@"from"] ?: entry[@"time"] doubleValue];
      double length = entry[@"to"] == nil ? 0.0
        : [entry[@"to"] doubleValue] - from;
      NSString *text = sentence (entry);
      if (text != nil)
        Add (shot, from, weight + MIN (1.0, length / 20.0), entry, text);
    }
}

static NSString *SpanOf (NSDictionary *entry)
{
  return Span ([entry[@"from"] doubleValue], [entry[@"to"] doubleValue]);
}

#pragma mark - The picture

+ (void)addPicture:(NSDictionary *)scan of:(VEAgentFootage *)footage
                to:(VEAgentShot *)shot
{
  if ([scan[@"looksLike"][@"sure"] doubleValue] >= kLeastSure)
    shot->entry[@"looksLike"] = scan[@"looksLike"][@"kind"];

  /* Where the scan itself has not looked closely. */
  Ranges *coarse = [footage filmRanges: scan[@"coarse"]];
  if ([coarse count] > 0)
    shot->entry[@"onlyGlancedAt"] = @{ @"ranges": @([coarse count]),
      @"seconds": VEAgentRounded (Length (coarse), 1),
      @"from": coarse[0][0], @"to": [coarse lastObject][1] };

  NSMutableArray *cuts = [NSMutableArray array];
  NSMutableArray *changes = [NSMutableArray array];
  for (NSDictionary *cut in [footage filmEntries: scan[@"cuts"]])
    {
      double time = [cut[@"time"] doubleValue];
      double within = [cut[@"within"] doubleValue];
      if ([cut[@"sure"] doubleValue] < kLeastSure)
        continue;
      if (within <= kLeastExact)
        [cuts addObject: VEAgentRounded (time, 1)];
      else
        [changes addObject:
          @[ @(MAX (footage.from, time - within)), @(time) ]];
    }
  for (NSArray<NSNumber *> *range in VEAgentUnion (changes, 0.05))
    Add (shot, [range[0] doubleValue], 2.0, nil,
      [Span ([range[0] doubleValue], [range[1] doubleValue])
        stringByAppendingString: @" the picture changes, by cuts or by "
                                 @"movement"]);
  if ([cuts count] > 0)
    shot->entry[@"cuts"] = cuts;

  AddList (shot, footage, scan, @"dissolves", 2.0, ^(NSDictionary *entry) {
    return [SpanOf (entry) stringByAppendingString: @" dissolve"]; });
  AddList (shot, footage, scan, @"fades", 3.0, ^(NSDictionary *entry) {
    return [NSString stringWithFormat: @"%@ fade through %@", SpanOf (entry),
                     entry[@"through"]]; });
  for (NSString *color in @[ @"black", @"white" ])
    AddList (shot, footage, scan, color, 4.0, ^(NSDictionary *entry) {
      return [NSString stringWithFormat: @"%@ only %@", SpanOf (entry),
                       color]; });
  for (NSString *light in @[ @"dark", @"bright" ])
    AddList (shot, footage, scan, light, 3.0, ^(NSDictionary *entry) {
      return [NSString stringWithFormat: @"%@ too %@", SpanOf (entry),
                       light]; });
  AddList (shot, footage, @{ @"stills": StillsOf (scan) }, @"stills", 1.5, ^(NSDictionary *entry) {
    BOOL frozen = [entry[@"frozen"] boolValue];
    double length = [entry[@"to"] doubleValue] - [entry[@"from"] doubleValue];
    return length < kLeastStill ? (NSString *)nil
      : [NSString stringWithFormat: @"%@ %@", SpanOf (entry),
                  frozen ? @"the picture is frozen" : @"nothing moves"]; });
  AddList (shot, footage, scan, @"activity", 1.5, ^(NSDictionary *entry) {
    return [NSString stringWithFormat: @"%@ activity%@", SpanOf (entry),
                     Place (entry)]; });
  AddList (shot, footage, scan, @"windows", 3.0, ^(NSDictionary *entry) {
    return [NSString stringWithFormat: @"%@ window %@%@",
      Second ([entry[@"time"] doubleValue]), entry[@"what"],
      Place (entry)]; });
  AddList (shot, footage, scan, @"scrolling", 2.5, ^(NSDictionary *entry) {
    return [NSString stringWithFormat: @"%@ scrolls %@%@", SpanOf (entry),
                     entry[@"direction"], Place (entry)]; });
  AddList (shot, footage, scan, @"typing", 3.0, ^(NSDictionary *entry) {
    return [NSString stringWithFormat: @"%@ typing%@", SpanOf (entry),
                     Place (entry)]; });
  AddList (shot, footage, scan, @"camera", 2.0, ^(NSDictionary *entry) {
    BOOL pan = [entry[@"what"] isEqual: @"pan"];
    return [NSString stringWithFormat: @"%@ camera %@", SpanOf (entry),
      pan ? [@"pans " stringByAppendingString: entry[@"direction"] ?: @""]
          : @"shakes"]; });
  for (NSDictionary *view in scan[@"views"])
    {
      Ranges *ranges = [footage filmRanges: view[@"ranges"]];
      if ([ranges count] < 2)
        continue;
      NSMutableArray *spans = [NSMutableArray array];
      for (NSArray<NSNumber *> *range in ranges)
        [spans addObject: Span ([range[0] doubleValue],
                                [range[1] doubleValue])];
      Add (shot, [ranges[0][0] doubleValue], 3.0, view,
        [@"the same view at " stringByAppendingString:
          [spans componentsJoinedByString: @" and "]]);
    }
}

/* Where the picture of the film stands still: that of the storyline, as long
 * as nothing moves over it. */
+ (Ranges *)stillnessOfFootage:(NSArray<VEAgentFootage *> *)footage
                      pictures:(NSDictionary *)pictures
                          from:(double)from to:(double)to
{
  NSMutableArray *moving = [NSMutableArray array];
  for (VEAgentFootage *item in footage)
    {
      if (!item.isSeen || [item.kind isEqualToString: @"title"])
        continue;
      Ranges *still = @[];
      if (item.hasMovingPicture)
        still = VEAgentUnion (PairsOf ([item filmEntries:
          StillsOf (pictures[item.path])]), 0.0);
      else if (item.clip.autoMotionPreset == VEAutoMotionPresetNone)
        continue;
      [moving addObjectsFromArray:
        VEAgentComplement (still, item.from, item.to)];
    }
  return VEAgentComplement (VEAgentUnion (moving, 0.05), from, to);
}

#pragma mark - The sound

/* "speech 1.0-4.2, 5.0-9.1" within a part of the film; nil for none. */
static NSString *Heard (NSString *what, Ranges *ranges, double from, double to)
{
  Ranges *here = VEAgentIntersection (ranges, @[ @[ @(from), @(to) ] ]);
  double gap = 1.0;
  here = Longer (VEAgentUnion (here, gap), 0.5);
  while ([here count] > kHeardRanges)
    here = VEAgentUnion (here, gap *= 1.5);
  if ([here count] == 0)
    return nil;
  if (Length (here) >= to - from - 0.2)
    return [what stringByAppendingString: @" throughout"];
  NSMutableArray *spans = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in here)
    [spans addObject: Span ([range[0] doubleValue], [range[1] doubleValue])];
  return [NSString stringWithFormat: @"%@ %@", what,
                   [spans componentsJoinedByString: @", "]];
}

/* Whether sound is heard there that nobody could look at. */
+ (BOOL)isSoundUnknownIn:(NSArray<VEAgentFootage *> *)footage
                  sounds:(NSDictionary *)sounds
                    from:(double)from to:(double)to
{
  for (VEAgentFootage *item in footage)
    if (item.isHeard && item.from < to && item.to > from
        && (item.path == nil || sounds[item.path] == nil
            || sounds[item.path][@"unreadable"] != nil))
      return YES;
  return NO;
}

/* The ranges of a list of the sound scans over all clips that are heard. */
+ (Ranges *)rangesOf:(NSString *)list
           inFootage:(NSArray<VEAgentFootage *> *)footage
              sounds:(NSDictionary *)sounds
{
  NSMutableArray *all = [NSMutableArray array];
  for (VEAgentFootage *item in footage)
    if (item.isHeard)
      [all addObjectsFromArray:
        PairsOf ([item filmEntries: sounds[item.path][list]])];
  return VEAgentUnion (all, 0.0);
}

+ (Ranges *)silenceOfFootage:(NSArray<VEAgentFootage *> *)footage
                      sounds:(NSDictionary *)sounds
                        from:(double)from to:(double)to
{
  NSMutableArray *heard = [NSMutableArray array];
  for (VEAgentFootage *item in footage)
    if (item.isHeard && item.path != nil)
      [heard addObjectsFromArray: VEAgentComplement (
        VEAgentUnion (PairsOf ([item filmEntries:
                                       sounds[item.path][@"silence"]]), 0.0),
        item.from, item.to)];
  return VEAgentComplement (VEAgentUnion (heard, 0.05), from, to);
}

+ (void)addClippingOf:(VEAgentFootage *)footage sound:(NSDictionary *)scan
                   to:(VEAgentShot *)shot
{
  NSUInteger places = 0;
  double first = 0.0;
  for (NSDictionary *entry in [footage filmEntries: scan[@"clipping"]])
    {
      if (places == 0)
        first = [entry[@"from"] doubleValue];
      places += [entry[@"count"] unsignedIntegerValue];
    }
  if (places > 0)
    Add (shot, first, 4.0, nil, [NSString stringWithFormat:
      @"%@ clipped sound begins, %lu places", Second (first),
      (unsigned long)places]);
}

#pragma mark - Together

/* Each shot tells its own part of a stretch that goes over several. */
+ (void)addLine:(NSString *)text of:(Ranges *)ranges least:(double)least
         weight:(double)weight to:(NSArray<VEAgentShot *> *)shots
{
  for (NSArray<NSNumber *> *range in Longer (ranges, least))
    for (VEAgentShot *shot in shots)
      {
        double from = MAX (shot->from, [range[0] doubleValue]);
        double to = MIN (shot->to, [range[1] doubleValue]);
        if (to - from < kLeastPart)
          continue;
        Add (shot, from, weight + MIN (1.0, (to - from) / 20.0), nil,
             [NSString stringWithFormat: @"%@ %@", Span (from, to), text]);
      }
}

+ (VEAgentShot *)shotOfFootage:(VEAgentFootage *)item
                       picture:(NSDictionary *)scan
{
  VEAgentShot *shot = [[VEAgentShot new] autorelease];
  shot->from = item.from;
  shot->to = item.to;
  shot->entry[@"clip"] = item.clip.uniqueID;
  shot->entry[@"kind"] = item.kind;
  shot->entry[@"from"] = VEAgentTime (item.from);
  shot->entry[@"to"] = VEAgentTime (item.to);
  [shot->entry addEntriesFromDictionary: item.words];
  if (!item.isOnStoryline)
    shot->entry[@"track"] = item.trackName;
  if (item.clip.isFrozen)
    shot->entry[@"frozen"] = @YES;
  else if (item.clip.speed != 1.0)
    shot->entry[@"speed"] = VEAgentValue (item.clip.speed);
  if (item.path == nil)
    shot->entry[@"missing"] = @YES;
  if (scan[@"unreadable"] != nil)
    shot->entry[@"unreadable"] = @YES;
  else if (scan != nil)
    [self addPicture: scan of: item to: shot];
  return shot;
}

+ (NSArray *)titlesOfFootage:(NSArray<VEAgentFootage *> *)footage
{
  NSMutableArray *titles = [NSMutableArray array];
  for (VEAgentFootage *item in footage)
    if ([item.kind isEqualToString: @"title"]
        && ![item.clip isKeystrokeCaption])
      {
        NSString *text = item.words[@"filmText"];
        if ([text length] > kLettersOfTitle)
          text = [[text substringWithRange:
            [text rangeOfComposedCharacterSequencesForRange:
              NSMakeRange (0, kLettersOfTitle)]]
            stringByAppendingString: @"..."];
        [titles addObject: @{ @"clip": item.clip.uniqueID,
          @"from": VEAgentTime (item.from), @"to": VEAgentTime (item.to),
          @"filmText": text }];
      }
  return titles;
}

+ (NSArray *)soundsOfFootage:(NSArray<VEAgentFootage *> *)footage
                      sounds:(NSDictionary *)sounds
{
  NSMutableArray *list = [NSMutableArray array];
  for (VEAgentFootage *item in footage)
    {
      if (![item.kind isEqualToString: @"sound"])
        continue;
      NSDictionary *scan = item.path == nil ? nil : sounds[item.path];
      NSMutableDictionary *entry = [NSMutableDictionary
        dictionaryWithDictionary: @{ @"clip": item.clip.uniqueID,
          @"track": item.trackName, @"from": VEAgentTime (item.from),
          @"to": VEAgentTime (item.to) }];
      [entry addEntriesFromDictionary: item.words];
      if (!item.isHeard)
        entry[@"silent"] = @YES;
      if (item.path == nil)
        entry[@"missing"] = @YES;
      if (scan[@"unreadable"] != nil)
        entry[@"unreadable"] = @YES;
      if (scan[@"loudness"] != nil)
        entry[@"loudness"] =
          VEAgentRounded ([scan[@"loudness"] doubleValue], 1);
      [list addObject: entry];
    }
  return list;
}

/* The answer as it is with what is left of the happenings. */
+ (NSDictionary *)answerWithShots:(NSArray<VEAgentShot *> *)shots
                           titles:(NSArray *)titles sounds:(NSArray *)sounds
                             from:(double)from to:(double)to
{
  NSMutableArray *clips = [NSMutableArray array];
  NSMutableArray<VEAgentShot *> *short_ = [NSMutableArray array];
  for (VEAgentShot *shot in shots)
    {
      NSMutableDictionary *entry =
        [NSMutableDictionary dictionaryWithDictionary: shot->entry];
      NSArray *lines = [shot->happenings sortedArrayUsingComparator:
        ^NSComparisonResult (VEAgentHappening *a, VEAgentHappening *b) {
          return a->from < b->from ? NSOrderedAscending
            : a->from > b->from ? NSOrderedDescending : NSOrderedSame;
        }];
      NSMutableArray *texts = [NSMutableArray array];
      for (VEAgentHappening *happening in lines)
        [texts addObject: happening->text];
      if ([texts count] > 0)
        entry[@"happens"] = texts;
      if (shot->leftOut > 0)
        [short_ addObject: shot];
      [clips addObject: entry];
    }
  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"from": VEAgentTime (from), @"to": VEAgentTime (to),
       @"clips": clips }];
  if ([titles count] > 0)
    answer[@"titles"] = titles;
  if ([sounds count] > 0)
    answer[@"sounds"] = sounds;

  [short_ sortUsingComparator:
    ^NSComparisonResult (VEAgentShot *a, VEAgentShot *b) {
      return a->leftOut > b->leftOut ? NSOrderedAscending
        : a->leftOut < b->leftOut ? NSOrderedDescending : NSOrderedSame;
    }];
  NSMutableArray *closer = [NSMutableArray array];
  for (VEAgentShot *shot in short_)
    if ([closer count] < 8)
      [closer addObject: @{ @"from": VEAgentTime (shot->from),
                            @"to": VEAgentTime (shot->to),
                            @"leftOut": @(shot->leftOut) }];
  if ([closer count] > 0)
    answer[@"lookCloser"] = closer;
  return answer;
}

/* Takes away what matters least, a tenth of it at a time. */
+ (BOOL)thinOut:(NSArray<VEAgentShot *> *)shots
{
  NSMutableArray<NSNumber *> *weights = [NSMutableArray array];
  for (VEAgentShot *shot in shots)
    for (VEAgentHappening *happening in shot->happenings)
      [weights addObject: @(happening->weight)];
  if ([weights count] == 0)
    return NO;
  [weights sortUsingSelector: @selector (compare:)];
  NSUInteger drop = MAX ((NSUInteger)1, [weights count] / 10);
  double limit = [weights[drop - 1] doubleValue];
  for (VEAgentShot *shot in shots)
    for (NSUInteger i = [shot->happenings count]; i-- > 0 && drop > 0; )
      if (shot->happenings[i]->weight <= limit)
        {
          [shot->happenings removeObjectAtIndex: i];
          shot->leftOut++;
          drop--;
        }
  return YES;
}

static NSArray *Before (NSArray<NSDictionary *> *entries, double time)
{
  NSMutableArray *kept = [NSMutableArray array];
  for (NSDictionary *entry in entries)
    if ([entry[@"from"] doubleValue] < time)
      [kept addObject: entry];
  return kept;
}

+ (NSDictionary *)listOfFootage:(NSArray<VEAgentFootage *> *)footage
                       pictures:(NSDictionary<NSString *, NSDictionary *> *)pictures
                         sounds:(NSDictionary<NSString *, NSDictionary *> *)sounds
                           from:(double)from to:(double)to
                     characters:(NSUInteger)most
{
  NSMutableArray<VEAgentShot *> *shots = [NSMutableArray array];
  NSMutableArray<VEAgentShot *> *storyline = [NSMutableArray array];
  double end = from;
  for (VEAgentFootage *item in footage)
    {
      if ([item.kind isEqualToString: @"sound"]
          || [item.kind isEqualToString: @"title"])
        continue;
      if (item.isOnStoryline)
        end = MAX (end, item.to);
      VEAgentShot *shot = [self shotOfFootage: item
        picture: item.hasMovingPicture ? pictures[item.path] : nil];
      if (item.isHeard && item.path != nil)
        [self addClippingOf: item sound: sounds[item.path] to: shot];
      [shots addObject: shot];
      if (item.isOnStoryline)
        [storyline addObject: shot];
    }
  /* What lies after the storyline has a line of its own. */
  if (to - end > 0.05)
    {
      VEAgentShot *rest = [[VEAgentShot new] autorelease];
      rest->from = end;
      rest->to = to;
      [rest->entry addEntriesFromDictionary: @{
        @"kind": @"nothing on the storyline",
        @"from": VEAgentTime (end), @"to": VEAgentTime (to) }];
      [shots addObject: rest];
      [storyline addObject: rest];
    }

  Ranges *silence = [self silenceOfFootage: footage sounds: sounds
                                      from: from to: to];
  Ranges *speech = [self rangesOf: @"speech" inFootage: footage
                           sounds: sounds];
  Ranges *music = [self rangesOf: @"music" inFootage: footage sounds: sounds];
  Ranges *still = [self stillnessOfFootage: footage pictures: pictures
                                      from: from to: to];
  BOOL hasSound = Length (silence) < to - from - 0.2;
  for (VEAgentShot *shot in hasSound ? storyline : @[])
    {
      NSMutableArray *heard = [NSMutableArray array];
      for (NSString *text in @[
             Heard (@"speech", speech, shot->from, shot->to) ?: @"",
             Heard (@"music", music, shot->from, shot->to) ?: @"",
             Heard (@"silence", silence, shot->from, shot->to) ?: @"" ])
        if ([text length] > 0)
          [heard addObject: text];
      if ([self isSoundUnknownIn: footage sounds: sounds from: shot->from
                              to: shot->to])
        [heard addObject: @"sound that cannot be read"];
      shot->entry[@"heard"] = [heard count] == 0 ? @"other sound"
        : [heard componentsJoinedByString: @"; "];
    }
  [self addLine: @"nothing moves and nothing is heard"
             of: VEAgentIntersection (still, silence) least: kLeastIdle
         weight: 3.0 to: storyline];
  [self addLine: @"speech over a still picture"
             of: VEAgentIntersection (still, speech)
          least: kLeastSpeechOverStill weight: 2.5 to: storyline];
  if (hasSound)
    [self addLine: @"the picture moves in silence"
               of: VEAgentIntersection (silence,
                     VEAgentComplement (still, from, to))
            least: kLeastSilentPicture weight: 1.5 to: storyline];

  NSArray *titles = [self titlesOfFootage: footage];
  NSArray *music_ = [self soundsOfFootage: footage sounds: sounds];
  NSDictionary *answer = [self answerWithShots: shots titles: titles
                                        sounds: music_ from: from to: to];
  while ([VEAgentJSONString (answer) length] > most && [self thinOut: shots])
    answer = [self answerWithShots: shots titles: titles sounds: music_
                              from: from to: to];

  /* So many clips that they alone are too long: the first of them. */
  NSUInteger all = [shots count];
  while ([VEAgentJSONString (answer) length] > most && [shots count] > 1)
    {
      NSUInteger keep = MAX ((NSUInteger)1, [shots count] * 9 / 10);
      double next = shots[keep]->from;
      [shots removeObjectsInRange:
        NSMakeRange (keep, [shots count] - keep)];
      NSMutableDictionary *part = [NSMutableDictionary dictionaryWithDictionary:
        [self answerWithShots: shots titles: Before (titles, next)
                       sounds: Before (music_, next) from: from to: next]];
      part[@"leftOut"] = @{ @"clips": @(all - [shots count]),
                            @"from": VEAgentTime (next) };
      answer = part;
    }
  return answer;
}

@end
