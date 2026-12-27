/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the inspector shows while no clip is selected. */

#import "InspectorControllerPrivate.h"

#import "VEClip.h"
#import "VEFrameSizeDialog.h"
#import "VEMediaAsset.h"
#import "VENumberText.h"
#import "VEProjectMetadata.h"
#import "VEProjectSettings.h"
#import "VEProxyManager.h"
#import "VESetFormatCommand.h"
#import "VESetProjectValueCommand.h"
#import "VEThumbnailCache.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEWaveformCache.h"
#import "VEWaveformStore.h"

@implementation InspectorController (ProjectRows)

/* The project's own values are commands, too, so they can be undone and
 * the project knows that it has something to save. */
- (void)bindRow:(VEInspectorRow *)row toKeyPath:(NSString *)keyPath
{
  NSString *name = row.undoName;
  row.value = ^id (VEProject *project) {
    return [project valueForKeyPath: keyPath] ?: @"";
  };
  row.command = ^VECommand *(VEProject *project, id value) {
    return [[[VESetProjectValueCommand alloc]
      initWithProject: project keyPath: keyPath value: value
                 name: name] autorelease];
  };
}

#pragma mark - Format

static NSString *TextOfSize(NSSize size)
{
  return [NSString stringWithFormat: @"%dx%d", (int)size.width,
                   (int)size.height];
}

/* The first clip of the film with a picture that has the value asked for;
 * a photo has no frame rate. */
- (VEMediaAsset *)firstPictureWith:(BOOL (^)(VEMediaAsset *asset))property
{
  VETimeline *timeline = _document.project.timeline;
  NSArray *clips = [timeline.mainTrack.clips
    arrayByAddingObjectsFromArray: [timeline allClips]];
  for (VEClip *clip in clips)
    {
      VEMediaAsset *asset = [_document.project assetWithID: clip.assetID];
      if (asset != nil && asset.mediaType != VEMediaTypeAudio
          && property(asset))
        return asset;
    }
  return nil;
}

- (VECommand *)commandForFrameSize:(NSSize)size
{
  return [[[VESetFormatCommand alloc]
    initWithProject: _document.project frameSize: size fps: 0.0
               name: _(@"Frame Size")] autorelease];
}

- (NSSize)frameSize
{
  VEProjectSettings *settings = _document.project.settings;
  return NSMakeSize(settings.width, settings.height);
}

- (VEInspectorRow *)frameSizeRow
{
  __block InspectorController *inspector = self;
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: @"project.frame-size"
                                 kind: VEInspectorRowPopup
                                label: _(@"Frame Size:")];
  row.undoName = _(@"Frame Size");
  row.toolTip =
    _(@"The width and height of the film in pixels, also called its resolution. Best the same as that of your camera, or upright for a film that is watched on a phone. Titles, zooms and effects are adapted when you change it.");
  NSMutableArray *choices = [NSMutableArray arrayWithArray: @[
    @[ _(@"1920 x 1080 (Full HD)"), @"1920x1080" ],
    @[ _(@"3840 x 2160 (4K UHD)"), @"3840x2160" ],
    @[ _(@"1280 x 720 (HD)"), @"1280x720" ],
    @[ _(@"1080 x 1920 (Vertical)"), @"1080x1920" ],
    @[ _(@"1080 x 1080 (Square)"), @"1080x1080" ]
  ]];
  NSMutableSet *listed = [NSMutableSet set];
  for (NSArray *choice in choices)
    [listed addObject: choice[1]];
  NSSize now = [self frameSize];
  if (![listed containsObject: TextOfSize(now)])
    [choices addObject: @[ [NSString stringWithFormat:
      _(@"%d x %d (Custom)"), (int)now.width, (int)now.height],
      TextOfSize(now) ]];
  VEMediaAsset *first = [self firstPictureWith: ^BOOL(VEMediaAsset *asset) {
    return asset.width > 1 && asset.height > 1;
  }];
  /* Even, as codecs want it. */
  NSSize firstSize = NSMakeSize(first.width / 2 * 2, first.height / 2 * 2);
  if (first != nil)
    [choices addObject: @[ [NSString stringWithFormat:
      _(@"Same as First Clip (%d x %d)"), (int)firstSize.width,
      (int)firstSize.height], @"first" ]];
  [choices addObject: @[ _(@"Custom Size..."), @"custom" ]];
  row.choices = choices;
  row.value = ^id (VEProject *project) {
    return TextOfSize([inspector frameSize]);
  };
  row.intercept = ^BOOL (id value) {
    if ([value isEqual: @"first"])
      return NSEqualSizes(firstSize, [inspector frameSize]);
    if (![value isEqual: @"custom"])
      return NO;
    /* The popup's menu is still open. */
    [inspector performSelector: @selector(runFrameSizeDialog) withObject: nil
                    afterDelay: 0.0];
    return YES;
  };
  row.command = ^VECommand *(VEProject *project, id value) {
    NSArray<NSString *> *sides = [value componentsSeparatedByString: @"x"];
    return [inspector commandForFrameSize: [value isEqual: @"first"]
      ? firstSize : NSMakeSize([sides[0] integerValue],
                               [sides[1] integerValue])];
  };
  return row;
}

- (void)runFrameSizeDialog
{
  if (_document == nil)
    return;
  NSSize now = [self frameSize];
  VEFrameSizeDialog *dialog =
    [[[VEFrameSizeDialog alloc] initWithSize: now] autorelease];
  if ([dialog runModal] && !NSEqualSizes(dialog.size, now))
    [self runCommands: @[ [self commandForFrameSize: dialog.size] ]
                named: _(@"Frame Size")];
}

/* Television in some countries runs one in a thousand slower than its name
 * says. */
static const double kSlower = 1000.0 / 1001.0;

/* A rate may be written with fewer digits than it has. */
static BOOL IsSameRate(double a, double b)
{
  return fabs(a - b) < 0.005;
}

- (VEInspectorRow *)frameRateRow
{
  __block InspectorController *inspector = self;
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: @"project.frame-rate"
                                 kind: VEInspectorRowPopup
                                label: _(@"Frame Rate:")];
  row.undoName = _(@"Frame Rate");
  row.toolTip =
    _(@"How many pictures the film shows in a second (fps). Best the same as that of your camera: 24 looks like cinema, 25 and 30 like television, 50 and 60 make fast movement smooth.");
  NSMutableArray *choices = [NSMutableArray array];
  NSArray *rates = @[ @(24.0 * kSlower), @24.0, @25.0, @(30.0 * kSlower),
                      @30.0, @50.0, @(60.0 * kSlower), @60.0 ];
  double now = _document.project.settings.fps;
  BOOL listed = NO;
  for (NSNumber *rate in rates)
    {
      [choices addObject: @[ [VENumberText stringWithFormat: _(@"%.5g fps"),
                                       [rate doubleValue]], rate ]];
      listed = listed || IsSameRate([rate doubleValue], now);
    }
  if (!listed)
    [choices addObject: @[ [VENumberText stringWithFormat:
      _(@"%.5g fps (Custom)"), now], @(now) ]];
  VEMediaAsset *first = [self firstPictureWith: ^BOOL(VEMediaAsset *asset) {
    return asset.framesPerSecond >= 1.0 && asset.framesPerSecond <= 240.0;
  }];
  double firstRate = first.framesPerSecond;
  if (first != nil)
    [choices addObject: @[ [VENumberText stringWithFormat:
      _(@"Same as First Clip (%.5g fps)"), firstRate], @"first" ]];
  row.choices = choices;
  row.value = ^id (VEProject *project) {
    for (NSNumber *rate in rates)
      if (IsSameRate([rate doubleValue], project.settings.fps))
        return rate;
    return @(project.settings.fps);
  };
  row.intercept = ^BOOL (id value) {
    return [value isEqual: @"first"]
      && IsSameRate(firstRate, inspector.document.project.settings.fps);
  };
  row.command = ^VECommand *(VEProject *project, id value) {
    return [[[VESetFormatCommand alloc]
      initWithProject: project frameSize: NSZeroSize
                  fps: [value isEqual: @"first"] ? firstRate
                                                 : [value doubleValue]
                 name: _(@"Frame Rate")] autorelease];
  };
  return row;
}

- (NSArray<VEInspectorSection *> *)sectionsForProject
{
  VEInspectorSection *project =
    [VEInspectorSection sectionWithIdentifier: @"project"
                                        title: _(@"Project")];
  [project.rows addObject: [VEInspectorRow noteWithText:
    _(@"Select a clip in the timeline to change how it looks, sounds and moves.")]];

  [project.rows addObject: [self frameSizeRow]];
  [project.rows addObject: [self frameRateRow]];

  VEInspectorRow *duration = [VEInspectorRow
    numberWithIdentifier: @"project.image-duration"
                   label: _(@"Still Duration:")
                 minimum: 1.0 maximum: 30.0 format: @"%.1f s"];
  duration.lowest = 0.1;
  duration.highest = 600.0;
  duration.undoName = _(@"Still Duration");
  duration.toolTip =
    _(@"The duration of still images, such as photos, that are added to the timeline from now on");
  duration.defaultValue =
    @([VEProjectSettings defaultSettings].defaultImageDuration);
  [self bindRow: duration toKeyPath: @"settings.defaultImageDuration"];
  [project.rows addObject: duration];

  VEInspectorRow *proxies =
    [VEInspectorRow rowWithIdentifier: @"project.proxies"
                                 kind: VEInspectorRowPopup
                                label: _(@"Proxies:")];
  proxies.undoName = _(@"Proxies");
  proxies.toolTip =
    _(@"A proxy is a smaller copy of a video that plays badly on this computer; you edit with the proxy, and the export always uses the original. Automatic makes proxies in the background, Ask tells you first what they cost, Never makes and uses none.");
  proxies.choices = @[ @[ _(@"Automatic"), @(VEProxyModeAutomatic) ],
                       @[ _(@"Never"), @(VEProxyModeNever) ],
                       @[ _(@"Ask"), @(VEProxyModeAsk) ] ];
  proxies.defaultValue = @([VEProjectSettings defaultSettings].proxyMode);
  [self bindRow: proxies toKeyPath: @"settings.proxyMode"];
  [project.rows addObject: proxies];

  VEInspectorSection *notes =
    [VEInspectorSection sectionWithIdentifier: @"notes" title: _(@"Notes")];
  VEInspectorRow *text =
    [VEInspectorRow rowWithIdentifier: @"project.notes"
                                 kind: VEInspectorRowLongText label: @""];
  text.undoName = _(@"Notes");
  text.toolTip = _(@"Anything you want to remember about this project");
  [self bindRow: text toKeyPath: @"metadata.notes"];
  [notes.rows addObject: text];

  return @[ project, notes ];
}

@end
