/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The undo audit: every edit the application offers is made, undone, redone
 * and undone again, the project's property list is compared each time, and
 * the document has to know that it has something to save.
 *
 * What is offered is counted mechanically: the test operates every control
 * the inspector shows for every kind of clip, and it fails when a command
 * class, or an edit the timeline view can ask for, has not been audited.
 * What is not an edit is listed here and, with the reasons, in UNDO.md.
 * Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "VESpeedCommand.h"
#import "VEMLTEngine.h"
#import "TimelineController+ClipSettings.h"
#import "TimelineController+Recording.h"
#import "TimelineController+Suggestions.h"
#import "InspectorController.h"
#import "VEInspectorRow.h"
#import "MediaLibraryController.h"
#import "VETimelineView.h"
#import "VEProject.h"
#import "VEFilmEdits.h"
#import "VERemoveRangeCommand.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VEAudioEffect.h"
#import "VEDuckingEffect.h"
#import "VEMediaAsset.h"
#import "VESubtitle.h"
#import "VETransitionModel.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEAssetCommands.h"
#import "VEAddRecordingCommand.h"
#import "VEAddSoundCommand.h"
#import "VEBatchCommand.h"
#import "VEClipStateCommand.h"
#import "VETrackStateCommand.h"
#import "VERecoveryStore.h"
#include <unistd.h>

@interface TimelineController (Testing) <VETimelineViewDelegate>
@end

@interface InspectorController (Testing)
- (void)addAudioEffectOfType:(NSMenuItem *)sender;
- (void)addLook:(NSMenuItem *)sender;
@end

static VideoDocument *document = nil;
static NSMutableSet *auditedCommands = nil;
@interface TimelineController (Audited)
- (void)placeAssets:(NSArray<VEMediaAsset *> *)dropped
             atTime:(double)time
      onTrackWithID:(NSString *)trackID;
@end

static NSMutableSet *auditedRequests = nil;

/* A copy of the project that later edits cannot reach. */
static id snapshot(void)
{
  NSData *data = [NSPropertyListSerialization
    dataWithPropertyList: [document.project plistRepresentation]
                  format: NSPropertyListBinaryFormat_v1_0
                 options: 0
                   error: NULL];
  return [NSPropertyListSerialization propertyListWithData: data
                                                   options: 0
                                                    format: NULL
                                                     error: NULL];
}

/* Where two property lists differ, for the message of a failed test. */
static NSString *difference(id a, id b)
{
  if ([a isEqual: b])
    return nil;
  if ([a isKindOfClass: [NSDictionary class]]
      && [b isKindOfClass: [NSDictionary class]])
    {
      NSMutableSet *keys = [NSMutableSet setWithArray: [a allKeys]];
      [keys addObjectsFromArray: [b allKeys]];
      for (id key in keys)
        {
          NSString *deeper = difference(a[key], b[key]);
          if (deeper != nil)
            return [NSString stringWithFormat: @"%@.%@", key, deeper];
        }
    }
  if ([a isKindOfClass: [NSArray class]] && [b isKindOfClass: [NSArray class]]
      && [a count] == [b count])
    for (NSUInteger i = 0; i < [a count]; i++)
      {
        NSString *deeper = difference(a[i], b[i]);
        if (deeper != nil)
          return [NSString stringWithFormat: @"%lu.%@", (unsigned long)i,
                           deeper];
      }
  return [NSString stringWithFormat: @" %@ and %@", a, b];
}

/* What was put off until later has happened, and what that put off. */
static void letTheApplicationFollow(void)
{
  for (int round = 0; round < 3; round++)
    {
      NSMutableArray *done = [NSMutableArray array];
      [done performSelector: @selector(addObject:) withObject: @"done"
                 afterDelay: 0.0];
      while ([done count] == 0)
        [[NSRunLoop currentRunLoop]
          runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.001]];
    }
}

static void recordCommand(id command)
{
  [auditedCommands addObject: NSStringFromClass([command class])];
  if ([command isKindOfClass: [VEGroupCommand class]])
    for (id part in [command valueForKey: @"commands"])
      recordCommand(part);
}

static void audit(NSString *name, void (^edit)(void))
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  VECommandStack *stack = document.commandStack;
  [stack removeAllCommands];
  [document setDirty: NO];
  id before = snapshot();
  edit();
  letTheApplicationFollow();
  id after = snapshot();
  PASS(![after isEqual: before], "%s changes the project", [name UTF8String]);
  PASS([document isDocumentEdited], "%s is something to save",
       [name UTF8String]);
  PASS([stack canUndo], "%s can be undone", [name UTF8String]);
  if ([stack canUndo])
    {
      recordCommand([[stack valueForKey: @"undoStack"] lastObject]);
      NSUInteger steps = 0;
      for (; [stack canUndo]; steps++)
        [document.timelineController handleUndo: nil];
      letTheApplicationFollow();
      id undone = snapshot();
      PASS(steps == 1, "%s is one step (%lu)", [name UTF8String],
           (unsigned long)steps);
      PASS([undone isEqual: before], "undo takes %s back (%s)",
           [name UTF8String],
           [difference(before, undone) UTF8String] ?: "equal");
      for (NSUInteger i = 0; i < steps; i++)
        [document.timelineController handleRedo: nil];
      letTheApplicationFollow();
      id redone = snapshot();
      PASS([redone isEqual: after], "redo repeats %s (%s)", [name UTF8String],
           [difference(after, redone) UTF8String] ?: "equal");
      for (NSUInteger i = 0; i < steps; i++)
        [document.timelineController handleUndo: nil];
      letTheApplicationFollow();
      undone = snapshot();
      PASS([undone isEqual: before], "and %s can be undone again (%s)",
           [name UTF8String],
           [difference(before, undone) UTF8String] ?: "equal");
    }
  [pool release];
}

/* An edit the timeline view asks its delegate for. */
static void auditRequest(NSString *selector, void (^edit)(void))
{
  [auditedRequests addObject: selector];
  audit(selector, edit);
}

static void auditCommand(NSString *name, VECommand *command)
{
  audit(name, ^{ [document.commandStack executeCommand: command]; });
  [command release];
}

static VEMediaAsset *addAsset(NSString *name, VEMediaType type, BOOL sound)
{
  VEMediaAsset *asset = [[[VEMediaAsset alloc] init] autorelease];
  asset.uniqueID = name;
  asset.name = name;
  asset.mediaType = type;
  asset.durationSeconds = type == VEMediaTypeImage ? 0.0 : 20.0;
  asset.width = 640;
  asset.height = 360;
  asset.framesPerSecond = 25.0;
  asset.hasAudio = sound;
  [document.project addAsset: asset];
  return asset;
}

static VEClip *newClip(NSString *assetID, double seconds)
{
  VEClip *clip = [[VEClip clipWithAssetID: assetID] autorelease];
  clip.uniqueID = [@"clip-" stringByAppendingString: assetID];
  clip.sourceIn = 1.0;
  clip.sourceOut = 1.0 + seconds;
  return clip;
}

/* The smallest lookup table there is, which changes nothing. */
static NSString *lookupTable(NSString *name)
{
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-undo-audit-%d-%@.cube", (int)getpid(),
              name]];
  [@"LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n"
    writeToFile: path atomically: YES encoding: NSASCIIStringEncoding
          error: NULL];
  return path;
}

/* A film with one clip of every kind; the first has everything set that
 * the inspector has rows for. */
static void makeFilm(void)
{
  /* The viewer draws the film after every edit; a small one is quicker. */
  document.project.settings.width = 160;
  document.project.settings.height = 90;
  VETimeline *timeline = document.project.timeline;
  addAsset(@"beach", VEMediaTypeVideo, YES);
  addAsset(@"dog", VEMediaTypeVideo, YES);
  addAsset(@"photo", VEMediaTypeImage, NO);
  addAsset(@"overlay", VEMediaTypeVideo, YES);
  addAsset(@"music", VEMediaTypeAudio, YES);
  addAsset(@"unused", VEMediaTypeVideo, YES);

  VEClip *beach = newClip(@"beach", 8.0);
  for (VEEffectDefinition *definition in [VEEffectCatalog allEffects])
    {
      VEEffect *effect =
        [VEEffectCatalog freshEffectWithID: definition.effectID];
      if (definition.needsFile)
        effect.filePath = lookupTable(@"first");
      [beach.effects addObject: effect];
    }
  NSDictionary *numbers = @{ @"gain": @3.0, @"threshold": @-20.0,
    @"ratio": @4.0, @"attack": @10.0, @"release": @100.0, @"roomSize": @0.5,
    @"damping": @0.5, @"wetDry": @0.3, @"strength": @0.5, @"target": @-23.0 };
  for (NSNumber *type in @[ @(VEAudioEffectTypeEQ),
                            @(VEAudioEffectTypeCompressor),
                            @(VEAudioEffectTypeReverb),
                            @(VEAudioEffectTypeNoiseReduction),
                            @(VEAudioEffectTypeNormalize) ])
    [beach.audioEffects addObject:
      [VEAudioEffect audioEffectWithType: [type integerValue]
                                  params: numbers]];
  [beach.opacityKeyframes setValue: 0.2 atTime: 0.0];
  [beach.opacityKeyframes setValue: 0.9 atTime: 2.0];
  VEDuckingEffect *ducking = [[VEDuckingEffect alloc]
    initWithReduction: 0.4 transitionDuration: 0.5];
  ducking.enabled = YES;
  beach.duckingEffect = ducking;
  [ducking release];
  beach.transitionOut = [[VETransitionModel
    transitionWithID: VETransitionDissolve durationSeconds: 1.0]
    autorelease];
  VEClip *dog = newClip(@"dog", 6.0);
  dog.sourceIn = 2.0;
  dog.sourceOut = 8.0;
  dog.colorLabelHex = @"FF0000";
  [timeline appendClipsToMain: @[ beach, dog, newClip(@"photo", 5.0) ]];
  [timeline packMainTrack];

  VEClip *overlay = newClip(@"overlay", 4.0);
  overlay.sourceIn = 2.0;
  overlay.sourceOut = 6.0;
  overlay.timelineStart = 2.0;
  [[timeline trackForKind: VETrackKindOverlay] addClip: overlay];
  VEClip *music = newClip(@"music", 15.0);
  music.timelineStart = 1.0;
  [[timeline trackForKind: VETrackKindMusic] addClip: music];
  VEClip *title = [[VEClip titleClipWithText: @"The End"
                             durationSeconds: 3.0] autorelease];
  title.uniqueID = @"clip-title";
  title.timelineStart = 10.0;
  [[timeline trackForKind: VETrackKindTitles] addClip: title];

  [[document.timelineController timelineView] reloadData];
}

#pragma mark - The inspector

/* Rows that are not edits: they open something or work on files outside
 * the project. UNDO.md has the reasons. */
static BOOL rowIsNoEdit(VEInspectorRow *row)
{
  return [@[ @"replace", @"title.edit", @"effects.add", @"effects.add-sound" ]
           containsObject: row.identifier]
    || [row.identifier hasSuffix: @".file"];
}

/* Showing and hiding a section changes nothing in the project. */
static BOOL controlIsNoEdit(id control)
{
  VEInspectorRow *row = [document.inspectorController rowOfControl: control];
  if (row != nil)
    return rowIsNoEdit(row);
  return ![control isKindOfClass: [NSTextView class]]
    && [control action] == @selector(toggleSection:);
}

static void collectControls(NSView *view, NSMutableArray *controls)
{
  for (NSView *sub in [view subviews])
    {
      if ([sub isKindOfClass: [NSTextView class]])
        {
          if ([(NSTextView *)sub isEditable])
            [controls addObject: sub];
          continue;
        }
      if ([sub isKindOfClass: [NSScroller class]])
        continue;
      if ([sub isKindOfClass: [NSControl class]]
          && [(NSControl *)sub isEnabled]
          && [(NSControl *)sub action] != NULL
          && (![sub isKindOfClass: [NSTextField class]]
              || [(NSTextField *)sub isEditable]))
        [controls addObject: sub];
      collectControls(sub, controls);
    }
}

static NSArray *inspectorControls(void)
{
  NSMutableArray *controls = [NSMutableArray array];
  collectControls([(NSScrollView *)[document.inspectorController panel]
                    documentView], controls);
  return controls;
}

static NSString *describeControl(id control)
{
  VEInspectorRow *row = [document.inspectorController rowOfControl: control];
  return [NSString stringWithFormat: @"%@ (%@)",
                   row != nil ? row.identifier
                     : NSStringFromSelector([control action]),
                   [control class]];
}

/* What somebody would type into a field: something else of the same kind. */
static NSString *otherText(VEInspectorRow *row)
{
  NSString *text = [row.field stringValue];
  if ([text isEqualToString: @"Mixed"])
    return row.kind == VEInspectorRowNumber
      ? [NSString stringWithFormat: @"%g",
                  0.3 * row.minimum + 0.7 * row.maximum]
      : @"00:00:02:12";
  if ([[text componentsSeparatedByString: @":"] count] == 4)
    return [text isEqualToString: @"00:00:02:12"] ? @"00:00:03:00"
                                                  : @"00:00:02:12";
  NSScanner *scanner = [NSScanner scannerWithString: text];
  double number = 0.0;
  if (![scanner scanDouble: &number])
    return @"Something else";
  return [NSString stringWithFormat: @"%g",
                   number == 0.0 ? 1.0 : number * 0.5];
}

/* Moves, switches, chooses or types, like the user would. */
static void operate(id control)
{
  if ([control isKindOfClass: [NSTextView class]])
    {
      [control insertText: @"Call the band. "];
      return;
    }
  if ([control isKindOfClass: [NSSlider class]])
    {
      double now = [control doubleValue];
      double low = [control minValue];
      double high = [control maxValue];
      [control setDoubleValue: now < low + 0.6 * (high - low)
                                 ? now + 0.25 * (high - low)
                                 : now - 0.25 * (high - low)];
    }
  else if ([control isKindOfClass: [NSPopUpButton class]])
    [control selectItemAtIndex: [control indexOfSelectedItem] == 1 ? 2 : 1];
  else if ([control isKindOfClass: [NSTextField class]])
    [control setStringValue:
      otherText([document.inspectorController rowOfControl: control])];
  else if ([control isKindOfClass: [NSButton class]])
    [control setNextState];
  [control sendAction: [control action] to: [control target]];
}

static void selectClips(NSArray *names)
{
  NSMutableArray *ids = [NSMutableArray array];
  for (NSString *name in names)
    [ids addObject: [@"clip-" stringByAppendingString: name]];
  [document.timelineController timelineView].selectedClipIDs = ids;
  [document.timelineController timelineViewDidChangeSelection: nil];
  letTheApplicationFollow();
}

/* For this run only: a closed section has no controls to try. */
static void openAllSections(void)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *arguments = [NSMutableDictionary dictionaryWithDictionary:
    [defaults volatileDomainForName: NSArgumentDomain]];
  NSMutableDictionary *open = [NSMutableDictionary dictionary];
  for (NSString *name in @[ @"title", @"clip", @"speed", @"picture",
                            @"picture.more", @"picture.place", @"overlay.place", @"sound", @"sound.more",
                            @"effects", @"project", @"notes", @"storage" ])
    open[name] = @YES;
  arguments[@"InspectorOpenSections"] = open;
  [defaults removeVolatileDomainForName: NSArgumentDomain];
  [defaults setVolatileDomain: arguments forName: NSArgumentDomain];
}

static void auditInspector(NSString *kind, NSArray *names, double playhead)
{
  [[document.timelineController timelineView] setPlayheadTime: playhead];
  selectClips(names);
  NSUInteger count = [inspectorControls() count];
  PASS(count > 0, "%s has controls (%lu)", [kind UTF8String],
       (unsigned long)count);
  for (NSUInteger i = 0; i < count; i++)
    {
      NSArray *controls = inspectorControls();
      if ([controls count] != count)
        {
          PASS(NO, "%s shows the same controls after undo (%lu, %lu)",
               [kind UTF8String], (unsigned long)count,
               (unsigned long)[controls count]);
          return;
        }
      id control = controls[i];
      if (controlIsNoEdit(control))
        continue;
      audit([NSString stringWithFormat: @"%@: %@", kind,
                      describeControl(control)],
            ^{ operate(control); });
    }
}

/* What the menus and panels behind the buttons do. */
static void auditInspectorMenus(void)
{
  InspectorController *inspector = document.inspectorController;
  selectClips(@[ @"beach", @"dog" ]);
  for (VEEffectDefinition *effect in [VEEffectCatalog allEffects])
    /* One that needs a file asks for it first, in a modal panel. */
    if (!effect.needsFile)
      audit([@"Adding the effect " stringByAppendingString: effect.effectID],
            ^{ [inspector addEffectWithID: effect.effectID]; });
  NSMenuItem *item = [[[NSMenuItem alloc] init] autorelease];
  [item setRepresentedObject:
    [[[VEEffectCatalog allPresets] firstObject] presetID]];
  audit(@"Adding a look", ^{ [inspector addLook: item]; });
  for (NSInteger type = VEAudioEffectTypeEQ;
       type <= VEAudioEffectTypeNormalize; type++)
    audit([NSString stringWithFormat: @"Adding sound effect %ld", (long)type],
          ^{
            [item setTag: type];
            [inspector addAudioEffectOfType: item];
          });
  selectClips(@[ @"beach" ]);
  NSUInteger index = [[[document.project.timeline clipWithID: @"clip-beach"]
    .effects valueForKey: @"effectID"] indexOfObject: @"lut"];
  audit(@"Choosing a lookup table", ^{
    [inspector setFile: lookupTable(@"other") forEffectAtIndex: index]; });
}

#pragma mark - The timeline

static void auditTimeline(void)
{
  TimelineController *controller = document.timelineController;
  VETimelineView *view = [controller timelineView];
  VETimeline *timeline = document.project.timeline;
  NSString *beach = @"clip-beach", *overlay = @"clip-overlay";
  NSString *overlayTrack =
    [timeline trackForKind: VETrackKindOverlay].uniqueID;

  view.playheadTime = 3.0;
  selectClips(@[ @"beach" ]);
  auditRequest(@"timelineViewDidRequestSplitAtPlayhead:", ^{
    [controller timelineViewDidRequestSplitAtPlayhead: view]; });
  selectClips(@[ @"dog", @"music" ]);
  auditRequest(@"timelineViewDidRequestDeleteSelected:", ^{
    [controller timelineViewDidRequestDeleteSelected: view]; });
  selectClips(@[ @"beach" ]);
  auditRequest(@"timelineViewDidRequestCutSelected:", ^{
    [controller timelineViewDidRequestCutSelected: view]; });
  selectClips(@[ @"beach" ]);
  auditRequest(@"timelineViewDidRequestRippleDeleteSelected:", ^{
    [controller timelineViewDidRequestRippleDeleteSelected: view]; });
  selectClips(@[ @"dog", @"overlay" ]);
  auditRequest(@"timelineViewDidRequestDuplicateSelected:", ^{
    [controller timelineViewDidRequestDuplicateSelected: view]; });
  selectClips(@[ @"dog" ]);
  [controller timelineViewDidRequestCopySelected: view];
  auditRequest(@"timelineViewDidRequestPaste:", ^{
    [controller timelineViewDidRequestPaste: view]; });
  selectClips(@[ @"beach" ]);
  auditRequest(@"timelineViewDidRequestTrimStartToPlayhead:", ^{
    [controller timelineViewDidRequestTrimStartToPlayhead: view]; });
  selectClips(@[ @"beach" ]);
  auditRequest(@"timelineViewDidRequestTrimEndToPlayhead:", ^{
    [controller timelineViewDidRequestTrimEndToPlayhead: view]; });
  selectClips(@[ @"overlay", @"music" ]);
  auditRequest(@"timelineView:requestNudgeByFrames:", ^{
    [controller timelineView: view requestNudgeByFrames: 5]; });
  auditRequest(@"timelineView:requestCutToAngle:", ^{
    [controller timelineView: view requestCutToAngle: 1]; });
  auditRequest(@"timelineView:requestMoveClipWithID:andClipsWithIDs:"
               "toTrackWithID:atTime:", ^{
    [controller timelineView: view requestMoveClipWithID: overlay
             andClipsWithIDs: @[] toTrackWithID: overlayTrack atTime: 5.0]; });
  audit(@"Moving an overlay to the storyline", ^{
    [controller timelineView: view requestMoveClipWithID: overlay
             andClipsWithIDs: @[] toTrackWithID: timeline.mainTrack.uniqueID atTime: 0.0]; });
  auditRequest(@"timelineView:requestTrimClipWithID:edge:toTime:", ^{
    [controller timelineView: view requestTrimClipWithID: beach
                        edge: VETrimEdgeRight toTime: 4.0]; });
  /* What the drop of files does once they are read. */
  VEMediaAsset *dropped = [[[VEMediaAsset alloc] init] autorelease];
  dropped.uniqueID = @"dropped";
  dropped.name = @"dropped";
  dropped.mediaType = VEMediaTypeVideo;
  dropped.durationSeconds = 3.0;
  auditRequest(@"timelineView:requestInsertOfFiles:atTime:onTrackWithID:", ^{
    [controller placeAssets: @[ dropped ] atTime: 4.0
              onTrackWithID: timeline.mainTrack.uniqueID]; });
  auditRequest(@"timelineView:requestInsertOfAssetsWithIDs:"
               @"atTime:onTrackWithID:", ^{
    [controller timelineView: view requestInsertOfAssetsWithIDs: @[ @"dog" ]
                      atTime: 9.0 onTrackWithID: overlayTrack]; });
  /* Files are read before they come into the film. */
  NSString *photo = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-undo-audit-%d.png", (int)getpid()]];
  NSBitmapImageRep *dots = [[[NSBitmapImageRep alloc]
    initWithBitmapDataPlanes: NULL pixelsWide: 64 pixelsHigh: 36
               bitsPerSample: 8 samplesPerPixel: 3 hasAlpha: NO isPlanar: NO
              colorSpaceName: NSCalibratedRGBColorSpace
                 bytesPerRow: 0 bitsPerPixel: 0] autorelease];
  memset([dots bitmapData], 128, [dots bytesPerRow] * 36);
  [[dots representationUsingType: NSPNGFileType properties: @{}]
    writeToFile: photo atomically: YES];
  auditRequest(@"timelineView:requestInsertOfFiles:atTime:onTrackWithID:", ^{
    [controller timelineView: view
        requestInsertOfFiles: @[ [NSURL fileURLWithPath: photo] ]
                      atTime: 9.0 onTrackWithID: overlayTrack];
    for (int i = 0; i < 600 && ![document.commandStack canUndo]; i++)
      [[NSRunLoop currentRunLoop] runUntilDate:
        [NSDate dateWithTimeIntervalSinceNow: 0.1]]; });
  [[NSFileManager defaultManager] removeItemAtPath: photo error: NULL];

  selectClips(@[ @"dog" ]);
  audit(@"A transition from the picker", ^{
    [controller chooseTransitionForClipWithID: @"clip-beach"
                                         edge: VETransitionEdgeOut];
    [controller transitionPickerDidSelectTransition: [[VETransitionModel
      transitionWithID: VETransitionFadeToBlack durationSeconds: 0.5]
      autorelease]]; });
  auditRequest(@"timelineView:didRequestEditTitleClipWithID:", ^{
    [controller titlePanelDidUpdateTitleClip:
                  [timeline clipWithID: @"clip-title"]
                                 withPayload: @{ VETitleTextKey: @"Fin" }
                                      motion: VEAutoMotionPresetSlowZoomIn]; });
  /* The double click opens the same panel. */
  [auditedRequests addObject: @"timelineView:didDoubleClickTitleClipWithID:"];
  audit(@"A new title", ^{
    [controller titlePanelDidCreateTitleClip:
      [[VEClip titleClipWithText: @"New" durationSeconds: 2.0] autorelease]]; });

  auditRequest(@"timelineView:requestAddMarkerAtTime:", ^{
    [controller addMarkerAtPlayhead: nil]; });
  [controller addMarkerAtPlayhead: nil];
  NSString *marker = [timeline.markers.firstObject uniqueID];
  auditRequest(@"timelineView:requestRenameMarkerWithID:", ^{
    [controller timelineView: view requestRenameMarkerWithID: marker
                       label: @"Chorus"]; });
  auditRequest(@"timelineView:requestMoveMarkerWithID:toTime:", ^{
    [controller timelineView: view requestMoveMarkerWithID: marker
                      toTime: 7.0]; });
  auditRequest(@"timelineView:requestRemoveMarkerWithID:", ^{
    [controller timelineView: view requestRemoveMarkerWithID: marker]; });

  audit(@"Adding a track", ^{
    [controller addTrackOfKind: VETrackKindMusic]; });
  [controller addTrackOfKind: VETrackKindOverlay];
  NSString *track = [[timeline.tracks lastObject] uniqueID];
  audit(@"Removing a track", ^{ [controller removeTrackWithID: track]; });

  view.playheadTime = 4.0;
  audit(@"A freeze frame", ^{ [controller addFreezeFrameAtPlayhead]; });
  selectClips(@[ @"beach", @"dog" ]);
  audit(@"Trimming several clips", ^{
    [controller trimSelectedClipsBy: 0.5]; });
  selectClips(@[ @"beach", @"dog" ]);
  audit(@"Matching durations", ^{
    [controller matchDurationsForSelectedClips]; });
  selectClips(@[ @"beach", @"music" ]);
  audit(@"Labelling clips", ^{
    [controller setLabelColorHex: @"0000FF" onSelectedClips: YES]; });

  NSString *music = [timeline trackForKind: VETrackKindMusic].uniqueID;
  auditRequest(@"timelineView:requestHidden:ofTrackWithID:", ^{
    [controller timelineView: view requestHidden: YES
               ofTrackWithID: music]; });
  auditRequest(@"timelineView:requestMute:ofTrackWithID:", ^{
    [controller timelineView: view requestMute: YES ofTrackWithID: music]; });
  auditRequest(@"timelineView:requestSolo:ofTrackWithID:", ^{
    [controller timelineView: view requestSolo: YES ofTrackWithID: music]; });
}

static id later(void (^edit)(void))
{
  return [[edit copy] autorelease];
}

/* What the Clip menu, the clip's badge and the inspector share. */
static void auditClipSettings(void)
{
  TimelineController *controller = document.timelineController;
  selectClips(@[ @"dog", @"overlay" ]);
  NSDictionary *edits = @{
    @"speed": later(^{ [controller setSpeedForSelectedClips: 2.0]; }),
    @"speed and pitch": later(^{
      [controller setSpeedForSelectedClips: 0.5 keepsPitch: NO]; }),
    @"backwards": later(^{ [controller setReversedForSelectedClips: YES]; }),
    @"pitch": later(^{ [controller setKeepsPitchForSelectedClips: NO]; }),
    @"mute": later(^{ [controller setMutedForSelectedClips: YES]; }),
    @"volume": later(^{ [controller setVolumeForSelectedClips: 0.5]; }),
    @"sound in": later(^{ [controller setFadeInForSelectedClips: 1.0]; }),
    @"sound out": later(^{ [controller setFadeOutForSelectedClips: 1.0]; }),
    @"voice": later(^{ [controller setEnhancesVoiceForSelectedClips: YES]; }),
    @"loudness": later(^{ [controller setNormalizedForSelectedClips: YES]; }),
    @"rotate": later(^{ [controller rotateSelectedClipsBy: 90.0]; }),
    @"across": later(^{ [controller setFlippedHorizontallyForSelectedClips: YES]; }),
    @"down": later(^{ [controller setFlippedVerticallyForSelectedClips: YES]; }),
    @"picture in": later(^{ [controller setPictureFadeInForSelectedClips: 1.0]; }),
    @"picture out": later(^{ [controller setPictureFadeOutForSelectedClips: 1.0]; })
  };
  for (NSString *name in edits)
    audit([@"Clip menu: " stringByAppendingString: name], edits[name]);

  selectClips(@[ @"beach", @"dog" ]);
  NSDictionary *removals = @{
    @"remove effect": later(^{
      [controller removeEffectWithIDFromSelectedClips: @"blur"]; }),
    @"remove effects": later(^{ [controller removeEffectsFromSelectedClips]; }),
    @"remove transitions": later(^{ [controller removeTransitionsOfSelectedClips]; })
  };
  for (NSString *name in removals)
    audit([@"Clip menu: " stringByAppendingString: name], removals[name]);
}

/* The edits that belong to the library, the mixer and the panels. */
static void auditLibraryAndPanels(void)
{
  VEProject *project = document.project;
  MediaLibraryController *library = document.mediaLibraryController;
  VEMediaAsset *imported = [[[VEMediaAsset alloc] init] autorelease];
  imported.uniqueID = @"imported";
  imported.name = @"imported";
  audit(@"Importing", ^{ [library addImportedAssets: @[ imported ]]; });
  audit(@"Removing media", ^{
    [library removeAssets: @[ [project assetWithID: @"unused"] ]]; });
  audit(@"Renaming media", ^{
    [library renameAsset: [project assetWithID: @"dog"] to: @"Rex"]; });
  auditCommand(@"Locating missing media", [[VERelinkAssetsCommand alloc]
    initWithProject: project
             places: @{ @"dog": [NSURL fileURLWithPath:
               [[NSBundle mainBundle] executablePath]] }]);
  audit(@"Adding media to the film", ^{
    [library addAssetsToTimeline: @[ [project assetWithID: @"unused"] ]]; });

  /* Beside the music, so that it needs a track of its own. */
  VEClip *voice = [[VEClip clipWithAssetID: @"dog"] autorelease];
  voice.sourceOut = 2.0;
  VEClip *caption = [[VEClip titleClipWithText: @"X" durationSeconds: 1.0]
                       autorelease];
  caption.timelineStart = 1.0;
  auditCommand(@"Keystroke captions", [[VEAddCaptionsCommand alloc]
    initWithTimeline: project.timeline captions: @[ caption ]]);
  VEClip *recording = [[VEClip clipWithAssetID: @"beach"] autorelease];
  recording.sourceOut = 2.0;
  auditCommand(@"A recording in the film", [[VEAddRecordingCommand alloc]
    initWithTimeline: project.timeline picture: recording
              sounds: @[ voice ] captions: @[ caption ] atTime: 3.0]);
  auditCommand(@"Sound under the film", [[VEAddSoundCommand alloc]
    initWithTimeline: project.timeline clips: @[ voice ]
    preferredTrackID: nil atTime: 1.0 name: @"Voice-Over"]);
  auditCommand(@"Removing media in use", [[VERemoveAssetsCommand alloc]
    initWithProject: project assetIDs: @[ @"dog" ]]);
  VESubtitle *hello = [VESubtitle subtitleWithStart: 1.0 end: 2.0
                                               text: @"Hello"];
  auditCommand(@"Subtitles", [[VESetSubtitlesCommand alloc]
    initWithProject: project subtitles: @[ hello ] name: @"Subtitles"]);
  auditCommand(@"Ripple Delete Range", [[VERemoveRangeCommand alloc]
    initWithProject: project from: 1.0 to: 2.0 closesGap: YES]);
  auditCommand(@"Cutting several ranges at once",
    [[VEFilmEdits commandToCutRanges: @[ @[ @1.0, @2.0 ], @[ @5.0, @5.4 ] ]
      soundFade: 0.03 name: @"Cut" inProject: project] retain]);
  auditCommand(@"Lift Range", [[VERemoveRangeCommand alloc]
    initWithProject: project from: 1.0 to: 2.0 closesGap: NO]);
  auditCommand(@"The mixer", [[VETrackStateCommand alloc]
    initWithTimeline: project.timeline
             trackID: [project.timeline trackForKind: VETrackKindMusic].uniqueID
                name: @"Mixer"
            mutation: ^(VETrack *track) {
              track.gain = 0.5;
              track.pan = -1.0;
              track.muted = YES;
              track.soloed = YES;
            }]);
}

/* Commands that none of the actions above has run. */
static void auditRecordingEdits(void)
{
  TimelineController *controller = document.timelineController;
  VEClip *dog = [document.project.timeline clipWithID: @"clip-dog"];
  double start = dog.timelineStart;
  audit(@"Shorten Waiting, cut", ^{
    [controller shortenWaiting: @[ @[ dog, @4.0, @5.0 ],
                                   @[ dog, @6.0, @7.0 ] ]
                         speed: 0.0]; });
  audit(@"Shorten Waiting, speed up", ^{
    [controller shortenWaiting: @[ @[ dog, @4.0, @6.0 ] ] speed: 8.0]; });
  audit(@"Zoom to Area", ^{
    [[controller timelineView] setPlayheadTime: start + 2.0];
    [controller zoomToArea: NSMakeRect(0.2, 0.2, 0.5, 0.5)]; });
  audit(@"Hide Area", ^{
    [[controller timelineView] setPlayheadTime: start + 2.0];
    [controller hideArea: NSMakeRect(0.2, 0.2, 0.5, 0.5)
            fromPlayhead: NO]; });
  audit(@"Hide Area from Playhead", ^{
    [[controller timelineView] setPlayheadTime: start + 2.0];
    [controller hideArea: NSMakeRect(0.2, 0.2, 0.5, 0.5)
            fromPlayhead: YES]; });
}

static void auditRemainingCommands(void)
{
  auditRecordingEdits();
  VETimeline *timeline = document.project.timeline;
  double start = [timeline clipWithID: @"clip-dog"].timelineStart;
  auditCommand(@"Volume", [[VESetVolumeCommand alloc]
    initWithTimeline: timeline clipID: @"clip-dog" value: 0.0]);
  auditCommand(@"Opacity", [[VESetOpacityCommand alloc]
    initWithTimeline: timeline clipID: @"clip-dog" value: 0.0]);
  auditCommand(@"Speed with the voice", [[VESpeedCommand alloc]
    initWithProject: document.project
              clips: @[ [timeline clipWithID: @"clip-beach"] ] speed: 0.5
         keepsPitch: @NO]);
  auditCommand(@"Speed", [[VESetSpeedCommand alloc]
    initWithTimeline: timeline clipID: @"clip-beach" value: 2.0]);
  auditCommand(@"An effect's number", [[VESetEffectParameterCommand alloc]
    initWithTimeline: timeline clipID: @"clip-beach" effectIndex: 0
      parameterNamed: @"level" value: 2.0]);
  auditCommand(@"Title text", [[VESetTitleTextCommand alloc]
     initWithTimeline: timeline clipID: @"clip-title"
    titlePayloadMerge: @{ VETitleTextKey: @"Fin" }]);
  auditCommand(@"Removing a transition", [[VERemoveTransitionCommand alloc]
    initWithTimeline: timeline clipID: @"clip-beach"
                edge: VETransitionEdgeOut]);
  auditCommand(@"Scale", [[VESetClipGeometryCommand alloc]
    initWithTimeline: timeline clipID: @"clip-overlay"
           parameter: VEClipGeometryScale value: 0.5]);
  auditCommand(@"Motion", [[VEApplyMotionPresetCommand alloc]
    initWithTimeline: timeline clipID: @"clip-photo"
              preset: VEMotionPresetZoomIn]);
  /* The second step cuts what the first one has made. */
  __block NSString *right = nil;
  VEBatchCommand *batch = [[VEBatchCommand alloc] initWithName: @"Batch"
    builders: @[ ^VECommand *(NSError **error) {
      (void)error;
      return [[[VESplitClipCommand alloc] initWithTimeline: timeline
        clipID: @"clip-dog" atTime: start + 1.0] autorelease];
    }, ^VECommand *(NSError **error) {
      (void)error;
      return [[[VEClipStateCommand alloc] initWithTimeline: timeline
        clipID: right name: @"Volume" mutation: ^(VEClip *clip) {
          clip.volume = 0.5;
        }] autorelease];
    }, ^VECommand *(NSError **error) {
      (void)error;
      return [[[VERemoveClipsCommand alloc] initWithTimeline: timeline
        clipIDs: @[ @"clip-dog" ]] autorelease];
    } ]];
  batch.didExecute = ^BOOL(NSUInteger index, VECommand *command,
                           NSError **error) {
    (void)error;
    if (index == 0)
      right = [[(VESplitClipCommand *)command rightClipID] retain];
    return YES;
  };
  auditCommand(@"Several steps in one", batch);
}

/* A drag is one step; the next drag of the same slider is another one. */
static void auditDragsOfClips(NSArray *names)
{
  VECommandStack *stack = document.commandStack;
  InspectorController *inspector = document.inspectorController;
  selectClips(names);
  NSMutableArray *rows = [NSMutableArray array];
  for (VEInspectorSection *section in [inspector sections])
    for (VEInspectorRow *row in section.rows)
      if (row.slider != nil && row.enabled)
        [rows addObject: row.identifier];
  for (NSString *name in rows)
    {
      [stack removeAllCommands];
      for (int drag = 0; drag < 2; drag++)
        {
          NSSlider *slider = [inspector rowNamed: name].slider;
          double low = [slider minValue];
          double width = [slider maxValue] - low;
          for (int step = 1; step <= 3; step++)
            {
              [slider setDoubleValue:
                low + width * (0.1 + 0.3 * drag + 0.07 * step)];
              [slider sendAction: [slider action] to: [slider target]];
            }
          letTheApplicationFollow();
        }
      NSUInteger steps = 0;
      for (; [stack canUndo]; steps++)
        [document.timelineController handleUndo: nil];
      letTheApplicationFollow();
      PASS(steps == 2, "two drags of %s for %lu clips are two steps (%lu)",
           [name UTF8String], (unsigned long)[names count],
           (unsigned long)steps);
    }
}

#pragma mark - Nothing left out

/* Requests of the timeline view that are not edits, see UNDO.md. */
static NSSet *requestsThatAreNoEdits(void)
{
  return [NSSet setWithObjects:
    @"timelineViewDidChangeSelection:", @"timelineViewDidChangePlayhead:",
    @"timelineViewDidRequestTogglePlayback:", @"timelineViewDidZoom:",
    @"timelineView:requestShuttle:", @"menuForTrackInTimelineView:",
    @"timelineViewDidChangeSnapping:", @"timelineViewDidRequestCopySelected:",
    @"timelineViewDidRequestSelectAll:", @"timelineViewDidRequestUndo:",
    @"timelineViewDidRequestRedo:", @"timelineViewDidRequestZoomToFit:",
    @"timelineViewDidRequestNextEdit:", @"timelineViewDidRequestPreviousEdit:",
    @"timelineView:isTrimmingClipWithID:edge:toTime:",
    @"timelineViewDidEndTrimming:",
    @"timelineView:didSelectSubtitleWithID:opens:",
    @"timelineViewDidRequestMarkIn:", @"timelineViewDidRequestMarkOut:",
    @"timelineView:requestResizeTrackWithID:toHeight:",
    @"menuForClipsInTimelineView:", @"speedMenuForTimelineView:",
    /* Only the viewer shows where the end would be. */
    @"timelineView:isTrimmingClipWithID:edge:toTime:",
    @"timelineViewDidEndTrimming:",
    @"timelineView:didSelectSubtitleWithID:opens:", nil];
}

static NSArray *requestsLeftOut(void)
{
  NSMutableArray *missing = [NSMutableArray array];
  unsigned int count = 0;
  struct objc_method_description *methods =
    protocol_copyMethodDescriptionList(@protocol(VETimelineViewDelegate),
                                       NO, YES, &count);
  for (unsigned int i = 0; i < count; i++)
    {
      NSString *name = NSStringFromSelector(methods[i].name);
      if (![auditedRequests containsObject: name]
          && ![requestsThatAreNoEdits() containsObject: name])
        [missing addObject: name];
    }
  free(methods);
  PASS(count > 30, "the timeline view's requests are known (%u)", count);
  return missing;
}

static NSArray *commandsLeftOut(void)
{
  /* Only their subclasses are ever executed. */
  NSSet *abstract = [NSSet setWithObjects: @"VECommand",
                           @"VEClipScalarCommand",
                           @"VETimelineCommand", nil];
  NSMutableArray *missing = [NSMutableArray array];
  int count = objc_getClassList(NULL, 0);
  Class *classes = malloc(sizeof(Class) * count);
  count = objc_getClassList(classes, count);
  for (int i = 0; i < count; i++)
    {
      Class class = classes[i];
      while (class != Nil && class != [VECommand class])
        class = class_getSuperclass(class);
      NSString *name = NSStringFromClass(classes[i]);
      if (class != Nil && ![abstract containsObject: name]
          && ![auditedCommands containsObject: name])
        [missing addObject: name];
    }
  free(classes);
  return missing;
}

static BOOL leaveTheEngineAlone(id self, SEL _cmd, VEProject *project,
                                NSError **error)
{
  (void)self; (void)_cmd; (void)project; (void)error;
  return YES;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  auditedCommands = [NSMutableSet new];
  auditedRequests = [NSMutableSet new];

  /* The media do not exist. Pictures in their place would be drawn after
   * each of some thousand edits, and say nothing about undo. */
  method_setImplementation(
    class_getInstanceMethod([VEMLTEngine class],
                            @selector(synchronizeWithProject:error:)),
    (IMP)leaveTheEngineAlone);

  document = [VideoDocument new];
  NSString *storeDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-undo-audit-%d", (int)getpid()]];
  VERecoveryStore *store =
    [[VERecoveryStore alloc] initWithDirectory: storeDir];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  makeFilm();

  auditTimeline();
  auditClipSettings();
  auditLibraryAndPanels();
  auditRemainingCommands();

  openAllSections();
  auditInspector(@"Clip", @[ @"beach" ], 3.0);
  auditInspector(@"Second clip", @[ @"dog" ], 9.0);
  auditInspector(@"Photo", @[ @"photo" ], 14.0);
  auditInspector(@"Overlay", @[ @"overlay" ], 3.0);
  auditInspector(@"Music", @[ @"music" ], 3.0);
  auditInspector(@"Title", @[ @"title" ], 11.0);
  /* The dissolve shows both of them. */
  auditInspector(@"Several clips", @[ @"beach", @"dog" ], 7.5);
  auditInspector(@"Clips of different kinds",
                 @[ @"beach", @"overlay", @"photo" ], 3.0);
  auditInspector(@"Project", @[], 0.0);
  auditInspectorMenus();
  [[document.timelineController timelineView] setPlayheadTime: 7.5];
  auditDragsOfClips(@[ @"beach" ]);
  auditDragsOfClips(@[ @"overlay" ]);
  auditDragsOfClips(@[ @"beach", @"dog" ]);
  auditDragsOfClips(@[]);

  NSArray *missing = requestsLeftOut();
  PASS([missing count] == 0,
       "every edit the timeline view asks for is audited (not: %s)",
       [[missing componentsJoinedByString: @", "] UTF8String]);
  missing = commandsLeftOut();
  PASS([missing count] == 0, "every command is audited (not: %s)",
       [[missing componentsJoinedByString: @", "] UTF8String]);

  [document close];
  [document release];
  for (NSString *path in @[ storeDir, lookupTable(@"first"),
                            lookupTable(@"other") ])
    [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  [arp release];
  return 0;
}
