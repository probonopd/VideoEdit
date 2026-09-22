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
    VETransitionDissolve: @"Dissolve",
    VETransitionSmoothDissolve: @"Dissolve",
    VETransitionAdditiveDissolve: @"Dissolve",
    VETransitionNonAddDissolve: @"Dissolve",
    VETransitionRandomDissolve: @"Random Dissolve",
    VETransitionWipeLeft: @"Wipe Left",
    VETransitionWipeRight: @"Wipe Right",
    VETransitionFadeToBlack: @"Through Black",
    VETransitionFadeFromBlack: @"Through Black",
    VETransitionFadeToWhite: @"Through White",
    VETransitionFadeFromWhite: @"Through White",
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

+ (instancetype)transitionWithID:(NSString *)transitionID
                 durationSeconds:(double)durationSeconds
{
  VETransitionModel *t = [[self alloc] init];
  t.transitionID = transitionID;
  t.durationSeconds = durationSeconds;
  return t;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _transitionID = VETransitionCut;
      _durationSeconds = 0.0;
    }
  return self;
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
    }
  return t;
}

- (NSDictionary *)serializedRepresentation
{
  return @{ @"transition-id": _transitionID,
            @"duration-seconds": @(_durationSeconds) };
}

- (id)copyWithZone:(NSZone *)zone
{
  VETransitionModel *copy =
    [[VETransitionModel allocWithZone: zone] init];
  copy->_transitionID = [_transitionID copy];
  copy->_durationSeconds = _durationSeconds;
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
