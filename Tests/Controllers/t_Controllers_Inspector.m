/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Whenever no clip is selected the inspector shows the project settings:
 * as soon as it gets its document at startup, and again when a clip
 * selection is cleared. Needs DISPLAY: the rows are real AppKit views. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "InspectorController.h"
#import "VideoDocument.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VETrack.h"
#import "VEKeyframes.h"
#import "VECommandStack.h"
#import "VEProjectSettings.h"
#import "VEProxyManager.h"
#import "VERecoveryStore.h"
#import "VEDuckingEffect.h"
#import "VEAutoMotionPreset.h"

@interface InspectorController (Testing)
- (void)autoMotionChanged:(id)sender;
- (void)duckingChanged:(id)sender;
- (void)widenLabelColumn;
- (void)addEffectWithID:(NSString *)effectID;
@end

/* The popup that offers a choice with this title. */
static NSPopUpButton *popupOffering(InspectorController *inspector,
                                    NSString *title)
{
  NSView *rows = [(NSScrollView *)[inspector panel] documentView];
  for (NSView *row in [rows subviews])
    if ([row isKindOfClass: [NSPopUpButton class]]
        && [(NSPopUpButton *)row indexOfItemWithTitle: title] >= 0)
      return (NSPopUpButton *)row;
  return nil;
}

/* Labels, not value fields: neither editable nor framed, yet painting
 * their own background. */
static NSUInteger boxedLabels(NSView *view)
{
  NSUInteger count = 0;
  for (NSView *sub in [view subviews])
    {
      if ([sub isKindOfClass: [NSTextField class]])
        {
          NSTextField *field = (NSTextField *)sub;
          if (![field isEditable] && ![field isBordered] && ![field isBezeled]
              && [field drawsBackground])
            count++;
        }
      count += boxedLabels(sub);
    }
  return count;
}

static CGFloat rightmostEdge(NSView *view)
{
  CGFloat edge = 0.0;
  for (NSView *row in [view subviews])
    edge = MAX(edge, NSMaxX([row frame]));
  return edge;
}

static BOOL showsGroup(InspectorController *inspector, NSString *title)
{
  NSView *rows = [(NSScrollView *)[inspector panel] documentView];
  for (NSView *row in [rows subviews])
    {
      if ([row isKindOfClass: [NSTextField class]]
          && [[(NSTextField *)row stringValue] isEqualToString: title])
        return YES;
    }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  InspectorController *inspector = [InspectorController new];
  VideoDocument *document = [VideoDocument new];
  PASS(!showsGroup(inspector, @"Project"),
       "no project settings without a document");

  inspector.document = document;
  PASS(showsGroup(inspector, @"Project"),
       "project settings show as soon as the inspector has its document");

  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceOut = 2.0;
  [document.project.timeline appendClipsToMain: @[ clip ]];
  [inspector showForClip: clip];
  PASS(showsGroup(inspector, @"Clip") && !showsGroup(inspector, @"Project"),
       "a selected clip replaces them");

  [inspector clearSelection];
  PASS(showsGroup(inspector, @"Project"),
       "clearing the selection brings them back");

  /* The pane width under GSScaleFactor 1.1: a document wider than its
   * clip view leaves a seam under the scroller. */
  {
    NSScrollView *panel = (NSScrollView *)[inspector panel];
    [panel setFrameSize: NSMakeSize(308.182, NSHeight([panel frame]))];
    [inspector clearSelection];
    CGFloat documentWidth = NSWidth([[panel documentView] frame]);
    CGFloat visibleWidth = NSWidth([[panel contentView] bounds]);
    PASS(documentWidth <= visibleWidth + 0.001,
         "the inspector's rows are never wider than what is visible"
         " (%.3f in %.3f)", documentWidth, visibleWidth);

    /* Full-width rows keep the same margin on both sides of what is
     * visible, whatever width the split view gave the pane. */
    [inspector showForClip: clip];
    NSView *replace = nil;
    NSTextField *speedStatus = nil;
    for (NSView *row in [[panel documentView] subviews])
      {
        if ([row isKindOfClass: [NSButton class]]
            && [[(NSButton *)row title] hasPrefix: @"Replace Media"])
          replace = row;
        if ([row isKindOfClass: [NSTextField class]]
            && [[(NSTextField *)row stringValue] hasPrefix: @"Speed: "])
          speedStatus = (NSTextField *)row;
      }
    visibleWidth = NSWidth([[panel contentView] bounds]);
    PASS(replace != nil
         && fabs(NSMaxX([replace frame]) - (visibleWidth - 8.0)) < 0.01,
         "a full-width button ends one margin before the right edge"
         " (%.3f, visible %.3f)", NSMaxX([replace frame]), visibleWidth);
    PASS(speedStatus != nil && ![speedStatus drawsBackground],
         "the speed status is a plain label without a white box");
    CGFloat rightmost = 0.0;
    for (NSView *row in [[panel documentView] subviews])
      rightmost = MAX(rightmost, NSMaxX([row frame]));
    PASS(rightmost <= visibleWidth - 8.0 + 0.01,
         "no row reaches into the right margin (%.3f, visible %.3f)",
         rightmost, visibleWidth);

    /* Plain labels (neither editable nor framed) never paint a box. */
    PASS(boxedLabels([panel documentView]) == 0,
         "no label of a clip's rows sits in a white box (%lu do)",
         (unsigned long)boxedLabels([panel documentView]));
    [inspector clearSelection];
    PASS(boxedLabels([panel documentView]) == 0,
         "nor of the project's (%lu do)",
         (unsigned long)boxedLabels([panel documentView]));
    [inspector showForClip: clip];

    /* A label longer than the label column, as some translations are
     * (German "Verstaerkung:"), widens the column: the control beside it starts
     * after the text, and the value fields stay where they were. */
    {
      NSTextField *volume = nil;
      NSSlider *volumeSlider = [inspector valueForKey: @"volumeSlider"];
      for (NSView *row in [[panel documentView] subviews])
        if ([row isKindOfClass: [NSTextField class]]
            && [[(NSTextField *)row stringValue] isEqualToString: @"Volume:"])
          volume = (NSTextField *)row;
      CGFloat rightBefore = rightmostEdge([panel documentView]);
      [volume setStringValue: @"Volume of the whole clip:"];
      [inspector widenLabelColumn];
      CGFloat textEnd = NSMinX([volume frame]) + [[volume cell] cellSize].width;
      PASS(volume != nil && NSMinX([volumeSlider frame]) >= textEnd,
           "a long label pushes its slider to the right (%.1f >= %.1f)",
           NSMinX([volumeSlider frame]), textEnd);
      PASS(fabs(rightmostEdge([panel documentView]) - rightBefore) < 0.01,
           "while the value column stays in place");
    }
    [inspector clearSelection];
  }

  /* --- an overlay clip can be placed, sized and turned, undoably --- */
  VEClip *overlay = [VEClip clipWithAssetID: @"asset"];
  overlay.sourceOut = 2.0;
  [[document.project.timeline trackForKind: VETrackKindOverlay]
    addClip: overlay];
  [overlay release];
  [inspector showForClip: overlay];
  PASS(showsGroup(inspector, @"Positioning"),
       "an overlay clip can be positioned");

  NSSlider *scale = [inspector valueForKey: @"scaleSlider"];
  NSSlider *rotation = [inspector valueForKey: @"rotationSlider"];
  PASS(scale != nil && rotation != nil,
       "with a size and a rotation of its own");

  [scale setDoubleValue: 0.5];
  [inspector sliderChanged: scale];
  PASS([overlay.scaleKeyframes valueAtTime: 0] == 0.5,
       "the slider scales the clip");
  [document.commandStack undo];
  PASS(overlay.scaleKeyframes.isEmpty, "and scaling can be undone");

  [rotation setDoubleValue: 90.0];
  [inspector sliderChanged: rotation];
  PASS([overlay.rotationKeyframes valueAtTime: 0] == 90.0,
       "the slider turns the clip");
  [document.commandStack undo];
  PASS(overlay.rotationKeyframes.isEmpty, "and turning can be undone");

  /* --- effects with several numbers have a slider for each --- */
  {
    VEEffect *grade = [VEEffectCatalog freshEffectWithID: @"grade"];
    [clip.effects addObject: grade];
    NSUInteger gradeIndex = [clip.effects count] - 1;
    [inspector showForClip: clip];

    NSSlider *gainBlue = [inspector sliderForEffectAtIndex: gradeIndex
                                            parameterNamed: @"gain-b"];
    NSSlider *liftRed = [inspector sliderForEffectAtIndex: gradeIndex
                                           parameterNamed: @"lift-r"];
    PASS(gainBlue != nil && liftRed != nil && gainBlue != liftRed,
         "every number of an effect has a slider of its own");
    PASS([gainBlue maxValue] == 3.0,
         "which goes as far as the number may (%g)", [gainBlue maxValue]);

    [gainBlue setDoubleValue: 2.5];
    [inspector effectSliderChanged: gainBlue];
    VEEffect *edited = clip.effects[gradeIndex];
    PASS([edited valueForParameterNamed: @"gain-b"] == 2.5,
         "moving one changes that number (%g)",
         [edited valueForParameterNamed: @"gain-b"]);
    PASS([edited valueForParameterNamed: @"lift-r"] == 0.0,
         "and no other (%g)", [edited valueForParameterNamed: @"lift-r"]);
    [document.commandStack undo];
    [clip.effects removeObjectAtIndex: gradeIndex];

    /* A lookup table works from a file the user picks. */
    VEEffect *lut = [VEEffectCatalog freshEffectWithID: @"lut"];
    [clip.effects addObject: lut];
    NSUInteger lutIndex = [clip.effects count] - 1;
    [inspector showForClip: clip];
    [inspector setFile: @"/tmp/look.cube" forEffectAtIndex: lutIndex];
    PASS_EQUAL(clip.effects[lutIndex].filePath, @"/tmp/look.cube",
               "a lookup table is given its file");
    [document.commandStack undo];
    PASS([clip.effects[lutIndex].filePath length] == 0,
         "and choosing it can be undone");
    [clip.effects removeObjectAtIndex: lutIndex];
  }

  /* --- how keyed values travel, for the whole clip at once --- */
  {
    [clip.opacityKeyframes setValue: 0.0 atTime: 0.0];
    [clip.opacityKeyframes setValue: 1.0 atTime: 1.0];
    [inspector showForClip: clip];
    NSPopUpButton *style = [inspector valueForKey: @"keyframeStylePopup"];
    PASS(style != nil && [style numberOfItems] == 3,
         "the clip offers straight, smooth and held keys");
    [style selectItemWithTitle: @"Smooth"];
    [inspector keyframeStyleChanged: style];
    PASS([clip.opacityKeyframes styleAtTime: 0.0] == VEKeyframeStyleSmooth,
         "choosing one changes how the clip's keys travel");
    [document.commandStack undo];
    PASS([clip.opacityKeyframes styleAtTime: 0.0] == VEKeyframeStyleLinear,
         "and that can be undone");
    [clip.opacityKeyframes removeValueAtTime: 0.0];
    [clip.opacityKeyframes removeValueAtTime: 1.0];
  }

  /* --- speed presets and reverse playback --- */
  [inspector showForClip: clip];
  NSPopUpButton *speedPreset = [inspector valueForKey: @"speedPresetPopup"];
  PASS(speedPreset != nil && [speedPreset numberOfItems] >= 5,
       "the inspector offers the common speeds");
  [speedPreset selectItemWithTitle: @"2x"];
  [inspector speedPresetChanged: speedPreset];
  PASS(clip.speed == 2.0, "choosing one changes the speed (%g)", clip.speed);
  [document.commandStack undo];
  PASS(clip.speed == 1.0, "and it can be undone (%g)", clip.speed);

  NSButton *reverse = [inspector valueForKey: @"reverseCheckbox"];
  PASS(reverse != nil, "and a clip can be played backwards");
  [reverse setState: NSOnState];
  [inspector reverseChanged: reverse];
  PASS(clip.isReversed == YES, "turning it on reverses the clip");
  [document.commandStack undo];
  PASS(clip.isReversed == NO, "and that can be undone too");

  /* --- a freeze frame has no speed or direction --- */
  clip.frozen = YES;
  [inspector showForClip: clip];
  PASS(![[inspector valueForKey: @"speedSlider"] isEnabled]
       && ![[inspector valueForKey: @"speedPresetPopup"] isEnabled]
       && ![[inspector valueForKey: @"reverseCheckbox"] isEnabled]
       && ![[inspector valueForKey: @"addSpeedKeyframeButton"] isEnabled],
       "a freeze frame offers no speed or direction to change");
  clip.frozen = NO;
  [inspector showForClip: clip];
  PASS([[inspector valueForKey: @"speedSlider"] isEnabled],
       "an ordinary clip does");

  /* --- start and duration can be typed as timecode --- */
  {
    VEClip *free = [VEClip clipWithAssetID: @"asset"];
    free.sourceOut = 4.0;
    free.timelineStart = 1.0;
    [[document.project.timeline trackForKind: VETrackKindMusic]
      addClip: free];
    [free release];
    [inspector showForClip: free];

    NSTextField *startField = [inspector valueForKey: @"startField"];
    NSTextField *durationField = [inspector valueForKey: @"durationField"];
    PASS([startField isEditable] && [durationField isEditable],
         "a clip beside the storyline can be placed and trimmed by typing");

    [startField setStringValue: @"00:00:02:00"];
    [inspector startFieldChanged: startField];
    PASS(fabs(free.timelineStart - 2.0) < 1e-6,
         "typing a start moves the clip there (%g)", free.timelineStart);
    [document.commandStack undo];
    PASS(fabs(free.timelineStart - 1.0) < 1e-6, "and it can be undone");

    [inspector showForClip: free];
    durationField = [inspector valueForKey: @"durationField"];
    [durationField setStringValue: @"00:00:03:00"];
    [inspector durationFieldChanged: durationField];
    PASS(fabs([free timelineDuration] - 3.0) < 1e-6,
         "typing a duration trims the clip (%g)", [free timelineDuration]);

    /* Nonsense leaves the clip alone and shows what it really is. */
    [inspector showForClip: free];
    durationField = [inspector valueForKey: @"durationField"];
    [durationField setStringValue: @"tomorrow"];
    [inspector durationFieldChanged: durationField];
    PASS(fabs([free timelineDuration] - 3.0) < 1e-6,
         "a time that is not a time changes nothing");
    PASS_EQUAL([durationField stringValue], @"00:00:03:00",
               "and the field says what the clip is again");

    /* On the storyline the start follows from the clips before it. */
    [inspector showForClip: clip];
    PASS(![[inspector valueForKey: @"startField"] isEditable],
         "a clip in the storyline cannot be placed by hand");
  }

  /* Edits made in the inspector are undoable like every other edit. */
  NSButton *stabilize = [inspector valueForKey: @"stabilizationCheckbox"];
  PASS(stabilize != nil, "a clip can be stabilized");
  [stabilize setState: NSOnState];
  [inspector stabilizationChanged: stabilize];
  PASS(clip.stabilizationEnabled == YES, "turning it on stabilizes the clip");
  [document.commandStack undo];
  PASS(clip.stabilizationEnabled == NO, "and that can be undone");

  NSPopUpButton *label = [inspector valueForKey: @"colorLabelPopup"];
  PASS(label != nil, "and given a colour label");
  [label selectItemWithTitle: @"Red"];
  [inspector colorLabelChanged: label];
  PASS_EQUAL(clip.colorLabelHex, @"FF0000", "which colours it");
  [document.commandStack undo];
  PASS(clip.colorLabelHex == nil, "and can be undone as well");

  /* --- project settings offer the proxy choice and count as an edit --- */
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-inspector-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [inspector clearSelection];
  NSPopUpButton *proxy = [inspector valueForKey: @"proxyModePopup"];
  PASS(proxy != nil && [proxy numberOfItems] == 3,
       "the project settings offer automatic, never and ask");
  [proxy selectItemAtIndex: 1];
  [inspector proxyModeChanged: proxy];
  PASS(document.project.settings.proxyMode == VEProxyModeNever,
       "choosing one changes the project");
  PASS([document isDocumentEdited],
       "and counts as an unsaved change");

  [inspector showForClip: clip];
  /* --- a still's motion and a clip's ducking are undoable --- */
  {
    VEClip *still = [VEClip titleClipWithText: @"Hello" durationSeconds: 3.0];
    [[document.project.timeline trackForKind: VETrackKindTitles]
      addClip: still];
    [still release];
    [inspector showForClip: still];

    NSString *zoomIn = VEAutoMotionPresetGetTitle(VEAutoMotionPresetSlowZoomIn);
    NSPopUpButton *motion = popupOffering(inspector, zoomIn);
    PASS(motion != nil, "a still offers motion");
    [motion selectItemWithTitle: zoomIn];
    [inspector autoMotionChanged: motion];
    PASS(still.autoMotionPreset == VEAutoMotionPresetSlowZoomIn,
         "choosing a motion gives it to the still");
    [document.commandStack undo];
    PASS(still.autoMotionPreset == VEAutoMotionPresetNone,
         "and undo takes it away again");

    NSButton *duck = [inspector valueForKey: @"duckingCheckbox"];
    PASS(duck != nil, "a clip can duck the music");
    [duck setState: NSOnState];
    [inspector duckingChanged: duck];
    PASS(still.duckingEffect != nil && still.duckingEffect.enabled,
         "turning ducking on ducks");
    [document.commandStack undo];
    PASS(still.duckingEffect == nil || !still.duckingEffect.enabled,
         "and undo turns it off again");
  }

  /* --- every slider of a clip can be taken back --- */
  {
    VEClip *shot = [VEClip clipWithAssetID: @"asset"];
    shot.sourceOut = 8.0;
    [document.project.timeline appendClipsToMain: @[ shot ]];
    [shot release];
    [inspector showForClip: shot];

    NSArray *sliders = @[
      @[ @"volumeSlider", @"volume", @0.5 ],
      @[ @"speedSlider", @"speed", @2.0 ],
      @[ @"opacitySlider", @"opacity", @0.5 ],
      @[ @"fadeInSlider", @"fadeInSeconds", @1.0 ],
      @[ @"fadeOutSlider", @"fadeOutSeconds", @1.0 ],
      @[ @"opacityFadeInSlider", @"opacityFadeInDuration", @1.0 ],
      @[ @"opacityFadeOutSlider", @"opacityFadeOutDuration", @1.0 ]
    ];
    for (NSArray *entry in sliders)
      {
        NSSlider *slider = [inspector valueForKey: entry[0]];
        double before = [[shot valueForKey: entry[1]] doubleValue];
        [slider setDoubleValue: [entry[2] doubleValue]];
        [inspector sliderChanged: slider];
        double after = [[shot valueForKey: entry[1]] doubleValue];
        PASS(slider != nil && fabs(after - [entry[2] doubleValue]) < 1e-6,
             "%s changes the clip", [entry[1] UTF8String]);
        [document.commandStack undo];
        PASS(fabs([[shot valueForKey: entry[1]] doubleValue] - before) < 1e-9,
             "undo takes the %s back", [entry[1] UTF8String]);
      }

    NSUInteger effects = [shot.effects count];
    [inspector addEffectWithID: @"brightness"];
    PASS([shot.effects count] == effects + 1, "an effect can be added");
    [document.commandStack undo];
    PASS([shot.effects count] == effects, "and undo removes it");
  }

  /* --- the selection is kept, however the caller holds it --- */
  {
    extern BOOL NSZombieEnabled;
    BOOL zombies = NSZombieEnabled;
    NSZombieEnabled = YES;
    VEClip *first = [document.project.timeline.mainTrack.clips firstObject];
    VEClip *second = [document.project.timeline.mainTrack.clips lastObject];
    double outOfSecond = second.sourceOut;
    double outOfFirst = first.sourceOut;
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    [inspector showForClips: [NSMutableArray arrayWithObjects: first, second,
                                             nil]];
    [inner release];
    PASS_RUNS([inspector setOutPointForSelectedClips],
              "the selection outlives the list it was shown with");
    PASS(first != second && fabs(second.sourceOut - outOfFirst) < 1e-9
         && fabs(outOfSecond - outOfFirst) > 1e-9,
         "and the buttons for several clips work on it (%g, was %g)",
         second.sourceOut, outOfSecond);
    [document.commandStack undo];

    /* A selected clip can leave the project while it is still shown. */
    VEClip *gone = [VEClip clipWithAssetID: @"asset"];
    [inspector showForClip: gone];
    [gone release];
    PASS_RUNS([inspector showForClip: first],
              "a clip that is shown is kept as long as it is shown");
    [inspector showForClips: @[ first, second ]];
    [inspector setDocument: nil];
    PASS([inspector valueForKey: @"selectedClips"] == nil
         && [inspector valueForKey: @"currentClip"] == nil,
         "an inspector without a document lets go of the clips");
    NSZombieEnabled = zombies;
  }

  PASS_RUNS([inspector release],
            "an inspector showing a clip is released without a crash");
  PASS_RUNS([document release],
            "a closed document tears its engine down without raising");
  [[NSFileManager defaultManager] removeItemAtPath:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-inspector-%d", (int)getpid()]]
                                             error: NULL];
  [arp release];
  return 0;
}
