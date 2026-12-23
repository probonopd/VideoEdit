/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETransitionModel.h"

static inline BOOL EQT(double a, double b)
{
  const double eps = 1e-9;
  return (a > b - eps) && (a < b + eps);
}

NSString * const VETransitionCut = @"cut";
NSString * const VETransitionDissolve = @"dissolve";
NSString * const VETransitionFadeToBlack = @"fadeToBlack";
NSString * const VETransitionFadeFromBlack = @"fadeFromBlack";
NSString * const VETransitionFadeToWhite = @"fadeToWhite";
NSString * const VETransitionFadeFromWhite = @"fadeFromWhite";
NSString * const VETransitionWipeLeft = @"wipeLeft";
NSString * const VETransitionWipeRight = @"wipeRight";
NSString * const VETransitionSmoothDissolve = @"smoothDissolve";
NSString * const VETransitionAdditiveDissolve = @"additiveDissolve";
NSString * const VETransitionNonAddDissolve = @"nonAddDissolve";
NSString * const VETransitionRandomDissolve = @"randomDissolve";
NSString * const VETransitionSqueeze = @"squeeze";
NSString * const VETransitionGrowIn = @"growIn";
NSString * const VETransitionFlyIn = @"flyIn";

@implementation VETransitionModel

- (BOOL)overlapsClips
{
  NSArray *overlapping = @[
    VETransitionDissolve, VETransitionSmoothDissolve,
    VETransitionAdditiveDissolve, VETransitionNonAddDissolve,
    VETransitionRandomDissolve, VETransitionWipeLeft, VETransitionWipeRight,
    VETransitionSqueeze, VETransitionGrowIn, VETransitionFlyIn
  ];
  return [overlapping containsObject: _transitionID];
}

+ (BOOL)isMoveTransitionID:(NSString *)transitionID
{
  return [@[ VETransitionSqueeze, VETransitionGrowIn, VETransitionFlyIn ]
           containsObject: transitionID];
}

+ (NSArray<NSString *> *)offeredTransitionIDs
{
  return @[ VETransitionCut, VETransitionDissolve, VETransitionRandomDissolve,
            VETransitionWipeLeft, VETransitionWipeRight,
            VETransitionFadeToBlack, VETransitionFadeToWhite,
            VETransitionSqueeze, VETransitionGrowIn, VETransitionFlyIn ];
}

+ (NSString *)displayNameForTransitionID:(NSString *)transitionID
{
  NSDictionary *names = @{
    VETransitionCut: @"Cut",
    VETransitionDissolve: @"Cross Dissolve",
    VETransitionSmoothDissolve: @"Cross Dissolve",
    VETransitionAdditiveDissolve: @"Cross Dissolve",
    VETransitionNonAddDissolve: @"Cross Dissolve",
    VETransitionRandomDissolve: @"Random Dissolve",
    VETransitionWipeLeft: @"Wipe Left",
    VETransitionWipeRight: @"Wipe Right",
    VETransitionFadeToBlack: @"Dip to Black",
    VETransitionFadeFromBlack: @"Dip to Black",
    VETransitionFadeToWhite: @"Dip to White",
    VETransitionFadeFromWhite: @"Dip to White",
    VETransitionSqueeze: @"Squeeze",
    VETransitionGrowIn: @"Grow In",
    VETransitionFlyIn: @"Fly In"
  };
  NSString *name = names[transitionID];
  if (name == nil)
    [NSException raise: NSInvalidArgumentException
                format: @"Unknown transition %@", transitionID];
  return name;
}

/* Widest border still worth calling a border. */
static const double kMaxBorderWidth = 0.25;

/* What a move looks like when it is chosen: a fly in arrives framed, the
 * way an effects machine bordered a picture it flew over another. */
static void VEApplyBorderDefaults(VETransitionModel *transition)
{
  if ([transition.transitionID isEqualToString: VETransitionFlyIn])
    {
      transition.borderWidth = 0.02;
      transition.borderColorHex = @"#FFFFFF";
    }
  else
    {
      transition.borderWidth = 0.0;
      transition.borderColorHex = nil;
    }
}

+ (instancetype)transitionWithID:(NSString *)transitionID
                 durationSeconds:(double)durationSeconds
{
  VETransitionModel *t = [[self alloc] init];
  t.transitionID = transitionID;
  t.durationSeconds = durationSeconds;
  VEApplyBorderDefaults(t);
  return t;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _transitionID = VETransitionCut;
      _durationSeconds = 0.0;
      _borderWidth = 0.0;
    }
  return self;
}

- (void)dealloc
{
  [_transitionID release];
  [_borderColorHex release];
  [super dealloc];
}

/* Choosing another transition brings the border that belongs to it. */
- (void)setTransitionID:(NSString *)transitionID
{
  if (_transitionID == transitionID)
    return;
  NSString *old = _transitionID;
  _transitionID = [transitionID copy];
  [old release];
  VEApplyBorderDefaults(self);
}

- (void)setBorderWidth:(double)width
{
  _borderWidth = MIN(MAX(width, 0.0), kMaxBorderWidth);
}

+ (instancetype)transitionWithSerializedRepresentation:(NSDictionary *)dict
{
  VETransitionModel *t = [[self alloc] init];
  if (dict != nil)
    {
      NSString *tid = dict[@"transition-id"];
      if (tid != nil)
        t.transitionID = tid;
      t.durationSeconds = [dict[@"duration-seconds"] doubleValue];
      VEApplyBorderDefaults(t);
      if (dict[@"border-width"] != nil)
        t.borderWidth = [dict[@"border-width"] doubleValue];
      if (dict[@"border-color-hex"] != nil)
        t.borderColorHex = dict[@"border-color-hex"];
    }
  return t;
}

- (NSDictionary *)serializedRepresentation
{
  NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"transition-id": _transitionID,
       @"duration-seconds": @(_durationSeconds) }];
  /* Only a border that is really drawn is written, so projects without
   * one read the same as before. */
  if (_borderWidth > 0.0)
    {
      d[@"border-width"] = @(_borderWidth);
      if (_borderColorHex != nil)
        d[@"border-color-hex"] = _borderColorHex;
    }
  return d;
}

- (id)copyWithZone:(NSZone *)zone
{
  VETransitionModel *copy =
    [[VETransitionModel allocWithZone: zone] init];
  copy->_transitionID = [_transitionID copy];
  copy->_durationSeconds = _durationSeconds;
  copy->_borderWidth = _borderWidth;
  copy->_borderColorHex = [_borderColorHex copy];
  return copy;
}

- (NSUInteger)hash
{
  return [_transitionID hash]
         ^ (NSUInteger)(_durationSeconds * 1000.0);
}

- (BOOL)isEqual:(id)object
{
  if (self == object)
    return YES;
  if ([object isKindOfClass: [VETransitionModel class]] == NO)
    return NO;
  VETransitionModel *o = object;
  return [_transitionID isEqual: o->_transitionID]
         && EQT(_durationSeconds, o->_durationSeconds);
}

@end
