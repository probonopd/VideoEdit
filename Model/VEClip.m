/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip.h"
#include <float.h>
#import "VEDuckingEffect.h"
#import "VEKeyframeAnimation.h"
#import "VETitleTemplate.h"
#import "VEAudioEffect.h"
#import "VESpeedKeyframe.h"

NSString * const VETitleTextKey = @"text";
NSString * const VETitleFontNameKey = @"fontName";
NSString * const VETitleFontSizeKey = @"fontSize";
NSString * const VETitleColorHexKey = @"colorHex";
NSString * const VETitleBackgroundColorHexKey = @"backgroundColorHex";
NSString * const VETitleBackgroundAlphaKey = @"backgroundAlpha";
NSString * const VETitleAlignmentKey = @"alignment";
NSString * const VETitlePlateKey = @"plate";
NSString * const VETitleRoleKey = @"role";
NSString * const VETitleRoleKeystroke = @"keystroke";
NSString * const VETitleRoleGap = @"gap";
NSString * const VETitlePositionXKey = @"position-x";
NSString * const VETitlePositionYKey = @"position-y";
NSString * const VETitleFadeInSecondsKey = @"fadeInSeconds";
NSString * const VETitleFadeOutSecondsKey = @"fadeOutSeconds";
NSString * const VETitleAnimationDurationKey = @"animationDuration";

@implementation VEClip
{
  NSMutableArray<VEEffect *> *_effects;
  NSMutableArray<VEAudioEffect *> *_audioEffects;
  VEKeyframes *_volumeKeyframes;
  VEKeyframes *_opacityKeyframes;
  VEKeyframes *_positionXKeyframes;
  VEKeyframes *_positionYKeyframes;
  VEKeyframes *_scaleKeyframes;
  VEKeyframes *_rotationKeyframes;
  NSMutableArray<VESpeedKeyframe *> *_speedKeyframes;
  NSMutableDictionary<NSString *, VEKeyframeAnimation *> *_keyframeAnimations;
  BOOL _stabilizationEnabled;
  VEBlendMode _blendMode;
  double _audioGain;
  NSString *_colorLabelHex;
}

@synthesize volumeKeyframes = _volumeKeyframes;
@synthesize opacityKeyframes = _opacityKeyframes;
@synthesize positionXKeyframes = _positionXKeyframes;
@synthesize positionYKeyframes = _positionYKeyframes;
@synthesize scaleKeyframes = _scaleKeyframes;
@synthesize rotationKeyframes = _rotationKeyframes;
@synthesize audioEffects = _audioEffects;
@synthesize speedKeyframes = _speedKeyframes;

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _uniqueID = [[[NSUUID UUID] UUIDString] copy];
      _speed = 1.0;
      _keepsPitch = YES;
      _volume = 1.0;
      _opacity = 1.0;
      _autoMotionPreset = VEAutoMotionPresetNone;
      _flipHorizontal = NO;
      _flipVertical = NO;
      _fillsFrame = NO;
      _rotationDegrees = 0.0;
      /* defaults chosen so a fresh clip is neutral in every dimension:
       * full speed, full loudness, fully opaque, no transitions */
      _effects = [NSMutableArray new];
      _audioEffects = [NSMutableArray new];
      _volumeKeyframes = [VEKeyframes new];
      _opacityKeyframes = [VEKeyframes new];
      _positionXKeyframes = [VEKeyframes new];
      _positionYKeyframes = [VEKeyframes new];
      _scaleKeyframes = [VEKeyframes new];
      _rotationKeyframes = [VEKeyframes new];
      _speedKeyframes = [NSMutableArray new];
      _stabilizationEnabled = NO;
      _blendMode = VEBlendModeNormal;
      _audioGain = 1.0;
      _opacityFadeInDuration = 0.0;
      _opacityFadeOutDuration = 0.0;
    }
  return self;
}

- (void)dealloc
{
  [_uniqueID release];
  [_assetID release];
  [_titlePayload release];
  [_colorLabelHex release];
  [_voiceSettings release];
  [_effects release];
  [_audioEffects release];
  [_volumeKeyframes release];
  [_opacityKeyframes release];
  [_positionXKeyframes release];
  [_positionYKeyframes release];
  [_scaleKeyframes release];
  [_rotationKeyframes release];
  [_speedKeyframes release];
  [_keyframeAnimations release];
  [_transitionIn release];
  [_transitionOut release];
  [_duckingEffect release];
  [super dealloc];
}

+ (instancetype)clipWithAssetID:(NSString *)assetID
{
  VEClip *c = [[self alloc] init];
  c.assetID = assetID;
  return c;
}

+ (instancetype)titleClipWithText:(NSString *)text
                   durationSeconds:(double)durationSeconds
{
  return [self titleClipWithText:text durationSeconds:durationSeconds usingTemplate:nil];
}

+ (instancetype)titleClipWithText:(NSString *)text
                   durationSeconds:(double)durationSeconds
                       usingTemplate:(VETitleTemplate *)template
{
  VEClip *c = [[self alloc] init];

  if (template != nil)
    {
      c.titlePayload = @{
        VETitleTextKey: text ?: @"",
        VETitleFontNameKey: template.fontName ?: @"Helvetica",
        VETitleFontSizeKey: @(template.fontSize) ?: @48,
        VETitleColorHexKey: template.textColorHex ?: @"#FFFFFF",
        VETitleBackgroundColorHexKey: template.backgroundColorHex ?: @"#000000",
        VETitleBackgroundAlphaKey: @(template.backgroundAlpha) ?: @1.0,
        VETitleAlignmentKey: template.alignment ?: @"center",
        VETitleFadeInSecondsKey: @(template.fadeIn),
        VETitleFadeOutSecondsKey: @(template.fadeOut),
        VETitleAnimationDurationKey: @(template.animationDuration)
      };
    }
  else
    {
      c.titlePayload = @{
        VETitleTextKey: text ?: @"",
        VETitleFontNameKey: @"Helvetica",
        VETitleFontSizeKey: @48,
        VETitleColorHexKey: @"#FFFFFF",
        VETitleBackgroundColorHexKey: @"#000000",
        VETitleBackgroundAlphaKey: @1.0,
        VETitleAlignmentKey: @"center",
        VETitleFadeInSecondsKey: @0.5,
        VETitleFadeOutSecondsKey: @0.5,
        VETitleAnimationDurationKey: @0.0
      };
    }

  c.sourceIn = 0.0;
  c.sourceOut = durationSeconds;
  return c;
}

- (BOOL)isTitleClip
{
  return _assetID == nil;
}

+ (instancetype)gapWithDuration:(double)seconds
{
  VEClip *gap = [self titleClipWithText: @"" durationSeconds: seconds];
  NSMutableDictionary *payload =
    [[gap.titlePayload mutableCopy] autorelease];
  payload[VETitleRoleKey] = VETitleRoleGap;
  gap.titlePayload = payload;
  return gap;
}

- (BOOL)isGap
{
  return [self isTitleClip]
    && [_titlePayload[VETitleRoleKey] isEqual: VETitleRoleGap]
    && [_titlePayload[VETitleTextKey] length] == 0;
}

- (double)sourceDuration
{
  double d = _sourceOut - _sourceIn;
  return d > 0.0 ? d : 0.0;
}

- (double)timelineDuration
{
  if (_frozen)
    return [self sourceDuration];
  if (_speed <= 0.0)
    {
      /* corrupt data must not divide by zero and take the engine down */
      return [self sourceDuration];
    }
  return [self sourceDuration] / _speed;
}

- (double)timelineEnd
{
  return _timelineStart + [self timelineDuration];
}

- (NSDictionary<NSString *, id> *)keyframeAnimations
{
  if (_keyframeAnimations == nil)
    {
      _keyframeAnimations = [[NSMutableDictionary alloc] init];
      for (NSString *name in @[ @"volume", @"opacity", @"positionX",
                                @"positionY", @"scale", @"rotation" ])
        _keyframeAnimations[name] = [[[VEKeyframeAnimation alloc]
          initWithPropertyName: name] autorelease];
    }
  return _keyframeAnimations;
}

/* How fast the media goes by; a held picture counts as normal speed. */
- (double)mediaSecondsPerSecond
{
  return _frozen || _speed <= 0.0 ? 1.0 : _speed;
}

- (double)sourceTimeAtTimelineTime:(double)t
{
  if (_frozen)
    return _sourceIn;
  double played = (t - _timelineStart) * [self mediaSecondsPerSecond];
  return _reversed ? _sourceOut - played : _sourceIn + played;
}

- (VEClip *)freezeFrameClipAtTimelineTime:(double)t duration:(double)seconds
{
  double played = (t - _timelineStart) * _speed;
  double frame = _frozen ? _sourceIn
    : (_reversed ? _sourceOut - played : _sourceIn + played);
  /* A title is still already. */
  NSParameterAssert(_assetID != nil);
  /* clipWithAssetID: hands back an owned clip. */
  VEClip *still = [[VEClip clipWithAssetID: _assetID] autorelease];
  still.frozen = YES;
  still.sourceIn = frame;
  still.sourceOut = frame + seconds;
  still.muted = YES;
  return still;
}

- (double)earliestStartWithMediaLength:(double)mediaLength
{
  if (_frozen || [self isTitleClip])
    return -DBL_MAX;
  double left = _reversed ? mediaLength - _sourceOut : _sourceIn;
  return _timelineStart - MAX(0.0, left) / [self mediaSecondsPerSecond];
}

- (double)latestEndWithMediaLength:(double)mediaLength
{
  if (_frozen || [self isTitleClip] || mediaLength <= 0.0)
    return DBL_MAX;
  double left = _reversed ? _sourceIn : mediaLength - _sourceOut;
  return [self timelineEnd] + MAX(0.0, left) / [self mediaSecondsPerSecond];
}

- (void)setAutoMotionPreset:(VEAutoMotionPreset)preset
{
  if (preset != _autoMotionPreset)
    _motionOffset = _motionLength = 0.0;
  _autoMotionPreset = preset;
}

- (void)fixMotion
{
  if (_motionLength <= 0.0)
    _motionLength = [self timelineDuration];
}

- (void)setTimelineStartTime:(double)t
{
  double removed = t - _timelineStart;
  double media = removed * [self mediaSecondsPerSecond];
  /* A held picture stays the same one and is only shown shorter. */
  if (_frozen || _reversed)
    _sourceOut -= media;
  else
    _sourceIn += media;
  /* A title has no media before its start to show. */
  if ([self isTitleClip] && _sourceIn < 0.0)
    {
      _sourceOut -= _sourceIn;
      _sourceIn = 0.0;
    }
  _timelineStart = t;
  if (_motionLength > 0.0)
    _motionOffset += removed;
  for (VEKeyframes *keys in [self allKeyframeTracks])
    [keys moveStartTo: removed];
}

- (void)setTimelineEndTime:(double)t
{
  double length = (t - _timelineStart) * [self mediaSecondsPerSecond];
  if (_reversed && !_frozen)
    _sourceIn = _sourceOut - length;
  else
    _sourceOut = _sourceIn + length;
}

- (NSDictionary *)serializedRepresentation
{
  /* Every edit writes down all clips twice, to know what it changed. */
  NSMutableDictionary *d = [NSMutableDictionary dictionaryWithCapacity: 24];
  d[@"unique-id"] = _uniqueID;
  if (_assetID != nil)
    d[@"asset-id"] = _assetID;
  else
    d[@"title-payload"] = _titlePayload ?: @{};
  d[@"timeline-start"] = @(_timelineStart);
  d[@"source-in"] = @(_sourceIn);
  d[@"source-out"] = @(_sourceOut);
  d[@"speed"] = @(_speed);
  if (!_keepsPitch)
    d[@"keeps-pitch"] = [NSNumber numberWithBool: NO];
  if (_reversed)
    d[@"reversed"] = @YES;
  if (_frozen)
    d[@"frozen"] = @YES;
  if (_enhancesVoice)
    d[@"enhances-voice"] = @YES;
  if (_voiceSettings != nil)
    d[@"voice-settings"] = _voiceSettings;
  d[@"volume"] = @(_volume);
  d[@"muted"] = @(_muted);
  d[@"opacity"] = @(_opacity);
  if (_fadeInSeconds > 0.0)
    d[@"fade-in"] = @(_fadeInSeconds);
  if (_fadeOutSeconds > 0.0)
    d[@"fade-out"] = @(_fadeOutSeconds);
  if (_autoMotionPreset != VEAutoMotionPresetNone)
    d[@"auto-motion-preset"] = @((NSInteger)_autoMotionPreset);
  if (_motionLength > 0.0)
    {
      d[@"motion-offset"] = @(_motionOffset);
      d[@"motion-length"] = @(_motionLength);
    }
  if (_flipHorizontal)
    d[@"flip-horizontal"] = @(_flipHorizontal);
  if (_flipVertical)
    d[@"flip-vertical"] = @(_flipVertical);
  if (_fillsFrame)
    d[@"fills-frame"] = @(_fillsFrame);
  if (_rotationDegrees != 0.0)
    d[@"rotation-degrees"] = @(_rotationDegrees);
  if (_blendMode != VEBlendModeNormal)
    d[@"blend-mode"] = @((NSInteger)_blendMode);

  if ([_effects count] > 0)
    {
      NSMutableArray *effs = [NSMutableArray array];
      for (VEEffect *e in _effects)
        [effs addObject: [e serializedRepresentation]];
      d[@"effects"] = effs;
    }
  if ([_audioEffects count] > 0)
    {
      NSMutableArray *audioeffs = [NSMutableArray array];
      for (VEAudioEffect *e in _audioEffects)
        [audioeffs addObject: [e serializedRepresentation]];
      d[@"audio-effects"] = audioeffs;
    }
  if (_transitionIn != nil)
    d[@"transition-in"] = [_transitionIn serializedRepresentation];
  if (_transitionOut != nil)
    d[@"transition-out"] = [_transitionOut serializedRepresentation];
  if (_duckingEffect != nil)
    d[@"ducking-effect"] = [_duckingEffect serializedRepresentation];

  NSString *names[] = { @"volume", @"opacity", @"position-x", @"position-y",
                        @"scale", @"rotation" };
  VEKeyframes *tracks[] = { _volumeKeyframes, _opacityKeyframes,
                            _positionXKeyframes, _positionYKeyframes,
                            _scaleKeyframes, _rotationKeyframes };
  NSMutableDictionary *kfOut = nil;
  for (int i = 0; i < 6; i++)
    if (!tracks[i].isEmpty)
      {
        if (kfOut == nil)
          d[@"keyframes"] = kfOut = [NSMutableDictionary dictionary];
        kfOut[names[i]] = [tracks[i] serializedRepresentation];
      }

  if ([_speedKeyframes count] > 0)
    {
      NSMutableArray *skfs = [NSMutableArray array];
      for (VESpeedKeyframe *skf in _speedKeyframes)
        [skfs addObject: [skf serializedRepresentation]];
      d[@"speed-keyframes"] = skfs;
    }

  if (_stabilizationEnabled)
    d[@"stabilization-enabled"] = @(_stabilizationEnabled);

  if (_audioGain != 1.0)
    d[@"audio-gain"] = @(_audioGain);

  if (_opacityFadeInDuration > 0.0)
    d[@"opacity-fade-in-duration"] = @(_opacityFadeInDuration);
  if (_opacityFadeOutDuration > 0.0)
    d[@"opacity-fade-out-duration"] = @(_opacityFadeOutDuration);

  if (_colorLabelHex != nil && [_colorLabelHex length] > 0)
    d[@"color-label-hex"] = _colorLabelHex;

  return d;
}

/* In the place of the empty ones of -init. */
static void ReadKeyframes(id plist, VEKeyframes **keyframes)
{
  if (![plist isKindOfClass: [NSArray class]])
    return;
  [*keyframes release];
  *keyframes = [VEKeyframes keyframesWithSerializedRepresentation: plist];
}

+ (instancetype)clipWithSerializedRepresentation:(NSDictionary *)dict
{
  VEClip *c = [[self alloc] init];
  if (dict == nil)
    return c;

  NSString *uid = dict[@"unique-id"];
  if (uid != nil)
    c.uniqueID = uid;

  c->_assetID = [dict[@"asset-id"] copy];
  if (c->_assetID == nil)
    c->_titlePayload = [dict[@"title-payload"] copy]
                         ?: [@{} copy];

  c->_timelineStart = [dict[@"timeline-start"] doubleValue];
  c->_sourceIn = [dict[@"source-in"] doubleValue];
  c->_sourceOut = [dict[@"source-out"] doubleValue];

  /* fall back to neutral values when absent rather than zeros that would
   * freeze or mute a clip after an old project file is loaded */
  double speed = [dict[@"speed"] doubleValue];
  c->_speed = speed > 0.0 ? speed : 1.0;
  NSNumber *keepsPitch = dict[@"keeps-pitch"];
  c->_keepsPitch = keepsPitch == nil || [keepsPitch boolValue];
  c->_reversed = [dict[@"reversed"] boolValue];
  c->_frozen = [dict[@"frozen"] boolValue];
  c->_enhancesVoice = [dict[@"enhances-voice"] boolValue];
  c->_voiceSettings = [dict[@"voice-settings"] copy];
  /* Only a missing value means the neutral one: a clip turned down to
   * nothing has to stay silent. */
  NSNumber *vol = dict[@"volume"];
  c->_volume = vol != nil ? MAX(0.0, [vol doubleValue]) : 1.0;
  c->_muted = [dict[@"muted"] boolValue];
  NSNumber *op = dict[@"opacity"];
  c->_opacity = op != nil ? MAX(0.0, [op doubleValue]) : 1.0;
  c->_fadeInSeconds = MAX(0.0, [dict[@"fade-in"] doubleValue]);
  c->_fadeOutSeconds = MAX(0.0, [dict[@"fade-out"] doubleValue]);
  NSInteger preset = [dict[@"auto-motion-preset"] integerValue];
  if (preset >= VEAutoMotionPresetNone && preset <= VEAutoMotionPresetPanAndZoom)
    c->_autoMotionPreset = (VEAutoMotionPreset)preset;
  c->_motionLength = MAX(0.0, [dict[@"motion-length"] doubleValue]);
  c->_motionOffset = [dict[@"motion-offset"] doubleValue];
  c->_flipHorizontal = [dict[@"flip-horizontal"] boolValue];
  c->_flipVertical = [dict[@"flip-vertical"] boolValue];
  c->_fillsFrame = [dict[@"fills-frame"] boolValue];
  c->_rotationDegrees = [dict[@"rotation-degrees"] doubleValue];
  NSInteger blendMode = [dict[@"blend-mode"] integerValue];
  if (blendMode >= VEBlendModeNormal && blendMode <= VEBlendModeExclusion)
    c->_blendMode = (VEBlendMode)blendMode;

  for (NSDictionary *ed in dict[@"effects"])
    [c->_effects addObject:
        [[VEEffect effectWithSerializedRepresentation: ed] autorelease]];

  for (NSDictionary *aed in dict[@"audio-effects"])
    [c->_audioEffects addObject:
        [[VEAudioEffect audioEffectWithSerializedRepresentation: aed]
          autorelease]];

  id tin = dict[@"transition-in"];
  if ([tin isKindOfClass: [NSDictionary class]])
    c->_transitionIn = [VETransitionModel
      transitionWithSerializedRepresentation: tin];
  id tout = dict[@"transition-out"];
  if ([tout isKindOfClass: [NSDictionary class]])
    c->_transitionOut = [VETransitionModel
      transitionWithSerializedRepresentation: tout];

  id de = dict[@"ducking-effect"];
  if ([de isKindOfClass: [NSDictionary class]])
    c->_duckingEffect = [VEDuckingEffect
      duckingEffectWithSerializedRepresentation: de];

  NSDictionary *kfs = dict[@"keyframes"];
  if ([kfs isKindOfClass: [NSDictionary class]])
    {
      ReadKeyframes(kfs[@"volume"], &c->_volumeKeyframes);
      ReadKeyframes(kfs[@"opacity"], &c->_opacityKeyframes);
      ReadKeyframes(kfs[@"position-x"], &c->_positionXKeyframes);
      ReadKeyframes(kfs[@"position-y"], &c->_positionYKeyframes);
      ReadKeyframes(kfs[@"scale"], &c->_scaleKeyframes);
      ReadKeyframes(kfs[@"rotation"], &c->_rotationKeyframes);
    }

  NSArray *skfs = dict[@"speed-keyframes"];
  if ([skfs isKindOfClass: [NSArray class]])
    {
      for (NSDictionary *skfd in skfs)
        {
          if (![skfd isKindOfClass: [NSDictionary class]])
            continue;
          VESpeedKeyframe *skf = [VESpeedKeyframe keyframeWithSerializedRepresentation: skfd];
          if (skf != nil)
            [c->_speedKeyframes addObject: skf];
        }
    }

  c->_stabilizationEnabled = [dict[@"stabilization-enabled"] boolValue];

  double audioGain = [dict[@"audio-gain"] doubleValue];
  c->_audioGain = audioGain > 0.0 ? audioGain : 1.0;

  c->_opacityFadeInDuration = [dict[@"opacity-fade-in-duration"] doubleValue];
  c->_opacityFadeOutDuration = [dict[@"opacity-fade-out-duration"] doubleValue];
  c->_colorLabelHex = [dict[@"color-label-hex"] copy];

  return c;
}

- (id)copyWithZone:(NSZone *)zone
{
  /* deep copy so commands can keep before/after snapshots without aliasing
   * effects, keyframes or transitions between undo states */
  VEClip *copy = [[VEClip allocWithZone: zone] init];
  [copy->_uniqueID release];
  copy->_uniqueID = [_uniqueID copy];
  copy->_assetID = [_assetID copy];
  copy->_titlePayload = [_titlePayload copy];
  copy->_timelineStart = _timelineStart;
  copy->_sourceIn = _sourceIn;
  copy->_sourceOut = _sourceOut;
  copy->_speed = _speed;
  copy->_keepsPitch = _keepsPitch;
  copy->_reversed = _reversed;
  copy->_frozen = _frozen;
  copy->_enhancesVoice = _enhancesVoice;
  copy->_voiceSettings = [_voiceSettings copy];
  copy->_volume = _volume;
  copy->_muted = _muted;
  copy->_opacity = _opacity;
  copy->_fadeInSeconds = _fadeInSeconds;
  copy->_fadeOutSeconds = _fadeOutSeconds;
  copy->_autoMotionPreset = _autoMotionPreset;
  copy->_motionOffset = _motionOffset;
  copy->_motionLength = _motionLength;
  copy->_flipHorizontal = _flipHorizontal;
  copy->_flipVertical = _flipVertical;
  copy->_fillsFrame = _fillsFrame;
  copy->_rotationDegrees = _rotationDegrees;
  copy->_stabilizationEnabled = _stabilizationEnabled;
  copy->_blendMode = _blendMode;
  copy->_audioGain = _audioGain;
  copy->_opacityFadeInDuration = _opacityFadeInDuration;
  copy->_opacityFadeOutDuration = _opacityFadeOutDuration;
  copy->_colorLabelHex = [_colorLabelHex copy];

  /* Copies of the effects, not the same objects, so that undo snapshots
   * and duplicated clips never share state. */
  for (VEEffect *e in _effects)
    {
      VEEffect *effectCopy = [e copyWithZone: zone];
      [copy->_effects addObject: effectCopy];
      [effectCopy release];
    }
  for (VEAudioEffect *ae in _audioEffects)
    {
      VEAudioEffect *audioCopy = [ae copyWithZone: zone];
      [copy->_audioEffects addObject: audioCopy];
      [audioCopy release];
    }
  if (_transitionIn != nil)
    copy->_transitionIn = [_transitionIn copyWithZone: zone];
  if (_transitionOut != nil)
    copy->_transitionOut = [_transitionOut copyWithZone: zone];
  if (_duckingEffect != nil)
    copy->_duckingEffect = [_duckingEffect copyWithZone: zone];

  /* -init already made empty ones; they go before the copies take their
   * place. */
  [copy->_volumeKeyframes release];
  [copy->_opacityKeyframes release];
  [copy->_positionXKeyframes release];
  [copy->_positionYKeyframes release];
  [copy->_scaleKeyframes release];
  [copy->_rotationKeyframes release];
  [copy->_speedKeyframes release];
  copy->_volumeKeyframes = [_volumeKeyframes copyWithZone: zone];
  copy->_opacityKeyframes = [_opacityKeyframes copyWithZone: zone];
  copy->_positionXKeyframes = [_positionXKeyframes copyWithZone: zone];
  copy->_positionYKeyframes = [_positionYKeyframes copyWithZone: zone];
  copy->_scaleKeyframes = [_scaleKeyframes copyWithZone: zone];
  copy->_rotationKeyframes = [_rotationKeyframes copyWithZone: zone];
  copy->_speedKeyframes = [[NSMutableArray alloc] initWithArray: _speedKeyframes copyItems: YES];

  return copy;
}

- (void)restoreFromSerializedRepresentation:(NSDictionary *)dict
{
  /* Deserialize into a throwaway clip and transplant its state; all the
   * plist parsing and validation then lives in exactly one place. The ID
   * must survive so tracks and commands keep pointing at this object. */
  VEClip *tmp = [VEClip clipWithSerializedRepresentation: dict];
  if (tmp == nil)
    return;

  /* Copies, not the throwaway clip's own strings: it is released at the
   * end of this method and would take them with it. */
  NSString *newID = [tmp->_uniqueID copy];
  [_uniqueID release];
  _uniqueID = newID;
  NSString *newAssetID = [tmp->_assetID copy];
  [_assetID release];
  _assetID = newAssetID;
  NSDictionary *newPayload = [tmp->_titlePayload copy];
  [_titlePayload release];
  _titlePayload = newPayload;
  _timelineStart = tmp->_timelineStart;
  _sourceIn = tmp->_sourceIn;
  _sourceOut = tmp->_sourceOut;
  _speed = tmp->_speed;
  _keepsPitch = tmp->_keepsPitch;
  _reversed = tmp->_reversed;
  _frozen = tmp->_frozen;
  _enhancesVoice = tmp->_enhancesVoice;
  self.voiceSettings = tmp->_voiceSettings;
  _volume = tmp->_volume;
  _muted = tmp->_muted;
  _opacity = tmp->_opacity;
  _fadeInSeconds = tmp->_fadeInSeconds;
  _fadeOutSeconds = tmp->_fadeOutSeconds;
  _autoMotionPreset = tmp->_autoMotionPreset;
  _motionOffset = tmp->_motionOffset;
  _motionLength = tmp->_motionLength;
  _flipHorizontal = tmp->_flipHorizontal;
  _flipVertical = tmp->_flipVertical;
  _fillsFrame = tmp->_fillsFrame;
  _rotationDegrees = tmp->_rotationDegrees;
  _stabilizationEnabled = tmp->_stabilizationEnabled;
  _blendMode = tmp->_blendMode;
  _audioGain = tmp->_audioGain;
  _opacityFadeInDuration = tmp->_opacityFadeInDuration;
  _opacityFadeOutDuration = tmp->_opacityFadeOutDuration;
  [_colorLabelHex release];
  _colorLabelHex = [tmp->_colorLabelHex copy];

  [_effects removeAllObjects];
  [_effects addObjectsFromArray: tmp->_effects];
  [_audioEffects removeAllObjects];
  [_audioEffects addObjectsFromArray: tmp->_audioEffects];

  [_transitionIn release];
  _transitionIn = [tmp->_transitionIn retain];
  [_transitionOut release];
  _transitionOut = [tmp->_transitionOut retain];
  [_duckingEffect release];
  _duckingEffect = [tmp->_duckingEffect retain];

  [_volumeKeyframes release];
  _volumeKeyframes = [tmp->_volumeKeyframes retain];
  [_opacityKeyframes release];
  _opacityKeyframes = [tmp->_opacityKeyframes retain];
  [_positionXKeyframes release];
  _positionXKeyframes = [tmp->_positionXKeyframes retain];
  [_positionYKeyframes release];
  _positionYKeyframes = [tmp->_positionYKeyframes retain];
  [_scaleKeyframes release];
  _scaleKeyframes = [tmp->_scaleKeyframes retain];
  [_rotationKeyframes release];
  _rotationKeyframes = [tmp->_rotationKeyframes retain];
  [_speedKeyframes removeAllObjects];
  [_speedKeyframes addObjectsFromArray: tmp->_speedKeyframes];

  [tmp release];                // factory method returns a +1 object
}

- (NSArray<VEKeyframes *> *)allKeyframeTracks
{
  return @[ _volumeKeyframes, _opacityKeyframes, _positionXKeyframes,
            _positionYKeyframes, _scaleKeyframes, _rotationKeyframes ];
}

- (NSArray<NSNumber *> *)keyframeTimes
{
  NSMutableSet<NSNumber *> *times = [NSMutableSet set];
  for (VEKeyframes *keys in [self allKeyframeTracks])
    {
      NSArray<NSNumber *> *own = [keys keyTimes];
      BOOL placement = keys != _volumeKeyframes && keys != _opacityKeyframes;
      if (placement && [own count] == 1
          && [own[0] doubleValue] <= 1.0e-6)
        {
          continue;
        }
      [times addObjectsFromArray: own];
    }
  return [[times allObjects] sortedArrayUsingSelector: @selector(compare:)];
}

- (void)removeKeyframesNear:(double)time within:(double)distance
{
  for (VEKeyframes *keys in [self allKeyframeTracks])
    {
      for (NSNumber *key in [keys keyTimes])
        {
          if (fabs([key doubleValue] - time) < distance)
            {
              [keys removeValueAtTime: [key doubleValue]];
            }
        }
    }
}

- (void)replaceSourceWithAssetID:(NSString *)newAssetID
{
  /* The clip owns its asset reference; overwriting it without letting
   * the old one go leaks it. */
  NSString *copy = [newAssetID copy];
  [_assetID release];
  _assetID = copy;
}

@end
