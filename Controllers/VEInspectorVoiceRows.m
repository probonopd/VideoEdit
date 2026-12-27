/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Enhance Voice in the Audio section: the switch, how much of it, how far
 * it is, and below that its stages by their names. */

#import "InspectorControllerPrivate.h"

#import "VEVoiceCache.h"
#import "VoiceEnhanceSettings.h"

static NSString * const kStatusRow = @"voice.status";

/* Of all clips that are shown together. */
typedef struct
{
  VEVoiceState state;
  double progress;
  NSError *error;
} VoiceStatus;

@implementation InspectorController (VoiceRows)

/* One that failed is what the user has to know, then one that is not
 * ready. */
- (VoiceStatus)voiceStatus
{
  VEVoiceCache *cache = [VEVoiceCache sharedCache];
  VoiceStatus status = { VEVoiceStateReady, 1.0, nil };
  double sum = 0.0;
  NSUInteger count = 0;
  for (VEClip *clip in [self shownClips])
    {
      VEVoiceRequest *request =
        [VEVoiceRequest requestForClip: clip inProject: self.document.project];
      if (request == nil)
        continue;
      count++;
      sum += [cache progressOfRequest: request];
      VEVoiceState state = [cache stateOfRequest: request];
      if (state == VEVoiceStateFailed)
        {
          status.state = state;
          status.error = [cache errorOfRequest: request];
        }
      else if (state != VEVoiceStateReady
               && status.state != VEVoiceStateFailed
               && status.state != VEVoiceStateRunning)
        status.state = state;
    }
  if (count > 0)
    status.progress = sum / count;
  return status;
}

- (NSString *)textOfVoiceStatus
{
  VoiceStatus status = [self voiceStatus];
  switch (status.state)
    {
    case VEVoiceStateReady:
      return _(@"The enhanced voice is ready.");
    case VEVoiceStateFailed:
      return [status.error localizedDescription];
    case VEVoiceStateRunning:
      return [NSString stringWithFormat: _(@"Preparing... %.0f%%"),
                       floor(status.progress * 100.0)];
    default:
      return _(@"Preparing...");
    }
}

- (void)addVoiceRowsForClip:(VEClip *)clip to:(VEInspectorSection *)section
{
  __block InspectorController *inspector = self;
  VEInspectorRow *on =
    [self checkboxOfProperty: @"enhancesVoice" label: _(@"Enhance Voice")
                     neutral: NO
                     toolTip: _(@"Makes a spoken recording clear with one click: takes out hiss and hum, evens out the level, and brings it to the usual loudness. Click again to compare it with the recording. Not for music.")];
  on.change = ^(VEClip *target, id value) {
    [VEVoiceRequest setEnhancesVoice: [value boolValue] ofClip: target];
  };
  [section.rows addObject: on];
  if (!clip.enhancesVoice)
    return;

  VEInspectorRow *preset =
    [VEInspectorRow rowWithIdentifier: @"voice.preset"
                                 kind: VEInspectorRowPopup
                                label: _(@"Preset:")];
  NSMutableArray *choices = [NSMutableArray array];
  for (VoiceEnhancePreset p = VoiceEnhancePresetLight;
       p <= VoiceEnhancePresetStrong; p++)
    [choices addObject: @[ _([VoiceEnhanceSettings titleOfPreset: p]), @(p) ]];
  preset.choices = choices;
  preset.undoName = _(@"Enhance Voice");
  preset.toolTip =
    _(@"How much is done to the voice. Light keeps some of the room and suits a good microphone, Strong is for a noisy room or a speaker who is far away.");
  preset.defaultValue = @([[VoiceEnhanceSettings defaultSettings] preset]);
  preset.value = ^id (VEClip *target) {
    return @([[VEVoiceRequest settingsOfClip: target] preset]);
  };
  preset.change = ^(VEClip *target, id value) {
    target.voiceSettings = [[[VEVoiceRequest settingsOfClip: target]
      settingsWithOtherPreset: [value integerValue]] dictionaryRepresentation];
  };
  [section.rows addObject: preset];

  /* A reason can need several lines, so it is a row that is laid out for
   * it; the others take turns in one line. */
  VoiceStatus status = [self voiceStatus];
  VEInspectorRow *note =
    [VEInspectorRow rowWithIdentifier: kStatusRow kind: VEInspectorRowNote
                                label: status.state == VEVoiceStateFailed
                                         ? [status.error localizedDescription]
                                         : _(@"Preparing...")];
  note.toolTip =
    _(@"The voice is processed once for the whole recording. Until it is ready you hear the recording as it is; an export waits for it.");
  note.value = ^id (VEClip *target) {
    (void)target;
    return [inspector textOfVoiceStatus];
  };
  [section.rows addObject: note];
}

- (VEInspectorSection *)voiceStagesSectionBelow:(VEInspectorSection *)section
{
  VEInspectorSection *stages =
    [VEInspectorSection sectionWithIdentifier: @"sound.voice"
                                        title: _(@"Enhance Voice Details")];
  stages.startsOpen = NO;
  stages.parentIdentifier = section.identifier;
  for (VoiceEnhanceStage stage = 0; stage < VoiceEnhanceStageCount; stage++)
    {
      VEInspectorRow *row = [VEInspectorRow
        rowWithIdentifier: [NSString stringWithFormat: @"voice.stage.%ld",
                                     (long)stage]
                     kind: VEInspectorRowCheckbox
                    label: _([VoiceEnhanceSettings titleOfStage: stage])];
      row.toolTip = _([VoiceEnhanceSettings explanationOfStage: stage]);
      row.undoName = _(@"Enhance Voice");
      row.defaultValue = @YES;
      row.value = ^id (VEClip *target) {
        return @([[VEVoiceRequest settingsOfClip: target] isStageOn: stage]);
      };
      row.change = ^(VEClip *target, id value) {
        target.voiceSettings = [[[VEVoiceRequest settingsOfClip: target]
          settingsWithStage: stage on: [value boolValue]]
            dictionaryRepresentation];
      };
      [stages.rows addObject: row];
    }
  return stages;
}

@end

@implementation InspectorController (Voice)

/* Only the line itself: a progress must not sweep away what is being typed
 * somewhere else. New rows are for a failure, and come when the control
 * that may have led here is done. */
- (void)voiceDidChange
{
  VEInspectorRow *row = [self rowNamed: kStatusRow];
  if (row == nil)
    return;
  VoiceStatus status = [self voiceStatus];
  NSString *failure = [status.error localizedDescription];
  BOOL showsFailure = ![row.label isEqualToString: _(@"Preparing...")];
  if (showsFailure != (failure != nil)
      || (failure != nil && ![failure isEqualToString: row.label]))
    {
      [NSObject cancelPreviousPerformRequestsWithTarget: self
                                               selector: @selector(refresh)
                                                 object: nil];
      [self performSelector: @selector(refresh) withObject: nil
                 afterDelay: 0.0
                    inModes: @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
      return;
    }
  [row showValue: row.value(nil) exceptIn: nil];
}

@end
