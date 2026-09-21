/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VideoDocument;
@class VEClip;
@class VEEffect;
@class VEAudioEffect;
@class VESpeedKeyframe;

@interface InspectorController : NSObject
{
  VideoDocument *_document;
  NSScrollView *_panel;
  NSView *_contentView;

  NSTextField *_titleField;
  NSTextField *_startField;
  NSTextField *_durationField;
  NSButton *_replaceMediaButton;
  NSSlider *_volumeSlider;
  NSTextField *_volumeField;
  NSButton *_volumeKeyframeButton;
  NSView *_volumeKeyframeTrack;
  NSSlider *_speedSlider;
  NSTextField *_speedField;
  NSPopUpButton *_speedPresetPopup;
  NSPopUpButton *_keyframeStylePopup;
  NSButton *_reverseCheckbox;
  NSSlider *_opacitySlider;
  NSTextField *_opacityField;
  NSButton *_opacityKeyframeButton;
  NSView *_opacityKeyframeTrack;
  NSSlider *_fadeInSlider;
  NSTextField *_fadeInField;
  NSSlider *_fadeOutSlider;
  NSTextField *_fadeOutField;
  NSSlider *_opacityFadeInSlider;
  NSTextField *_opacityFadeInField;
  NSSlider *_opacityFadeOutSlider;
  NSTextField *_opacityFadeOutField;

  NSSlider *_audioGainSlider;
  NSTextField *_audioGainField;

  NSSlider *_brightnessSlider;
  NSSlider *_contrastSlider;
  NSSlider *_saturationSlider;
  NSSlider *_blurSlider;
  NSSlider *_cropLeftSlider;
  NSSlider *_cropRightSlider;
  NSSlider *_cropTopSlider;
  NSSlider *_cropBottomSlider;

  NSTextField *_titleTextField;
  NSTextField *_titleFontField;
  NSTextField *_titleSizeField;
  NSTextField *_titleColorField;
  NSTextField *_titleBgColorField;

  NSPopUpButton *_transitionInPopup;
  NSPopUpButton *_transitionOutPopup;
  NSTextField *_transitionInDurationField;
  NSTextField *_transitionOutDurationField;

  NSButton *_duckingCheckbox;
  NSSlider *_duckingAmountSlider;
  NSTextField *_duckingAmountField;
  NSSlider *_duckingTransitionSlider;
  NSTextField *_duckingTransitionField;

  NSButton *_stabilizationCheckbox;

  NSButton *_addAudioEffectButton;
  NSPopUpButton *_audioEffectTypePopup;
  NSMutableArray *_audioEffectSliders;

  NSSlider *_positionXSlider;
  NSTextField *_positionXField;
  NSSlider *_positionYSlider;
  NSTextField *_positionYField;
  NSSlider *_scaleSlider;
  NSTextField *_scaleField;
  NSSlider *_rotationSlider;
  NSTextField *_rotationField;
  NSPopUpButton *_proxyModePopup;

  NSButton *_flipHorizontalButton;
  NSButton *_flipVerticalButton;
  NSPopUpButton *_rotationPopup;

  NSSlider *_imageDurationSlider;
  NSTextField *_imageDurationField;

  NSTextField *_authorField;
  NSTextField *_descriptionField;
  NSTextField *_creationDateField;
  NSTextField *_tagsField;
  NSTextView *_notesTextView;

  NSPopUpButton *_colorLabelPopup;

  NSTextField *_speedStatusField;
  NSButton *_addSpeedKeyframeButton;
  NSView *_speedKeyframeListView;
  NSMutableArray *_speedKeyframes;

  id _volumeAnimation;
  id _opacityAnimation;

  VEClip *_currentClip;
  VEEffect *_currentEffect;
  NSArray<VEClip *> *_selectedClips;
}

@property (nonatomic, assign) VideoDocument *document;

- (NSView *)panel;
- (void)showForClip:(VEClip *)clip;
- (void)showForClips:(NSArray<VEClip *> *)clips;
- (void)showForEffect:(VEEffect *)effect onClip:(VEClip *)clip;
- (void)showForTransitionOnClip:(VEClip *)clip edge:(NSInteger)edge;
- (void)clearSelection;
- (void)replaceMedia:(id)sender;
- (void)setInPointForSelectedClips;
- (void)setOutPointForSelectedClips;
- (void)matchDurationForSelectedClips;
- (void)sliderChanged:(id)sender;
- (void)proxyModeChanged:(id)sender;
- (void)startFieldChanged:(id)sender;
- (void)effectSliderChanged:(id)sender;
/* The slider that moves one number of one of the clip's effects. */
- (NSSlider *)sliderForEffectAtIndex:(NSUInteger)effectIndex
                      parameterNamed:(NSString *)name;
- (void)setFile:(NSString *)path forEffectAtIndex:(NSUInteger)index;
- (void)durationFieldChanged:(id)sender;
- (void)speedPresetChanged:(id)sender;
- (void)keyframeStyleChanged:(id)sender;
- (void)reverseChanged:(id)sender;
- (void)stabilizationChanged:(id)sender;
- (void)colorLabelChanged:(id)sender;
- (void)flipHorizontalChanged:(id)sender;
- (void)flipVerticalChanged:(id)sender;
- (void)rotationChanged:(id)sender;

@end
