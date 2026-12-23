/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the inspector shows while no clip is selected. */

#import "InspectorControllerPrivate.h"

#import "VEProjectMetadata.h"
#import "VEProjectSettings.h"
#import "VEProxyManager.h"
#import "VESetProjectValueCommand.h"
#import "VEThumbnailCache.h"
#import "VEWaveformCache.h"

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

- (NSArray<VEInspectorSection *> *)sectionsForProject
{
  VEInspectorSection *project =
    [VEInspectorSection sectionWithIdentifier: @"project"
                                        title: _(@"Project")];
  [project.rows addObject: [VEInspectorRow noteWithText:
    _(@"Select a clip in the timeline to change how it looks, sounds and moves.")]];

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
    _(@"Proxies are smaller copies of large videos that make editing smoother. The export always uses the original media");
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

  return @[ project, notes, [self storageSection] ];
}

- (VEInspectorSection *)storageSection
{
  __block InspectorController *inspector = self;
  VEInspectorSection *storage =
    [VEInspectorSection sectionWithIdentifier: @"storage"
                                        title: _(@"Cache")];
  storage.startsOpen = NO;
  [storage.rows addObject: [VEInspectorRow noteWithText:
    _(@"Thumbnails and waveforms of your media are cached so that they appear at once. They are made again when needed.")]];
  /* Adding up the files takes a while. */
  if (![self isOpen: storage])
    return storage;

  VEInspectorRow *thumbnails =
    [self cacheRowNamed: @"storage.thumbnails"
                   size: _(@"Thumbnail cache: %@")
                  bytes: [VEThumbnailCache sharedCache].cacheSize
                  clear: _(@"Clear Thumbnail Cache")
                     to: storage];
  thumbnails.perform = ^(id sender) {
    (void)sender;
    [[VEThumbnailCache sharedCache] clearCache];
    [inspector performSelector: @selector(refresh) withObject: nil
                    afterDelay: 0.0];
  };
  VEInspectorRow *waveforms =
    [self cacheRowNamed: @"storage.waveforms"
                   size: _(@"Waveform cache: %@")
                  bytes: [VEWaveformCache sharedCache].cacheSize
                  clear: _(@"Clear Waveform Cache")
                     to: storage];
  waveforms.perform = ^(id sender) {
    (void)sender;
    [[VEWaveformCache sharedCache] clearCache];
    [inspector performSelector: @selector(refresh) withObject: nil
                    afterDelay: 0.0];
  };
  return storage;
}

- (VEInspectorRow *)cacheRowNamed:(NSString *)identifier
                             size:(NSString *)format
                            bytes:(long long)bytes
                            clear:(NSString *)title
                               to:(VEInspectorSection *)section
{
  NSString *size =
    [NSByteCountFormatter stringFromByteCount: bytes
                    countStyle: NSByteCountFormatterCountStyleFile];
  [section.rows addObject: [VEInspectorRow noteWithText:
    [NSString stringWithFormat: format, size]]];
  VEInspectorRow *row =
    [VEInspectorRow rowWithIdentifier: identifier kind: VEInspectorRowButton
                                label: title];
  row.enabled = bytes > 0;
  row.toolTip =
    _(@"Frees the space on the disk. Your media and your project stay as they are");
  [section.rows addObject: row];
  return row;
}

@end
