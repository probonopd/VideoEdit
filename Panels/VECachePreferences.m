/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECachePreferences.h"
#import "VEDialogLayout.h"
#import "VEWaveformStore.h"
#import "VEProxyManager.h"
#import "VEThumbnailCache.h"
#import "VEWaveformCache.h"

static const CGFloat kSizeWidth = 90.0;

@implementation VECachePreferences
{
  /* All belong to the Preferences window, which stays. */
  NSTextField *_thumbnailSize, *_waveformSize, *_proxySize;
  NSButton *_thumbnailButton, *_waveformButton, *_proxyButton;
}

+ (instancetype)sharedPreferences
{
  static VECachePreferences *shared = nil;
  if (shared == nil)
    shared = [[self alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    [[NSNotificationCenter defaultCenter]
      addObserver: self selector: @selector(sizeDidChange:)
             name: VEFolderSizeDidChangeNotification object: nil];
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [super dealloc];
}

- (NSTextField *)sizeLabel
{
  NSTextField *label = [VEDialogLayout transparentLabelWithString: @""];
  [label setFrameSize: NSMakeSize(kSizeWidth, NSHeight([label frame]))];
  return label;
}

- (void)addRowsToLayout:(VEDialogLayout *)layout width:(CGFloat)width
{
  _thumbnailSize = [self sizeLabel];
  _waveformSize = [self sizeLabel];
  _proxySize = [self sizeLabel];
  _thumbnailButton =
    [VEDialogLayout pushButtonWithTitle: _(@"Clear Thumbnail Cache")
                                 target: self
                                 action: @selector(clearThumbnails:)];
  _waveformButton =
    [VEDialogLayout pushButtonWithTitle: _(@"Clear Waveform Cache")
                                 target: self
                                 action: @selector(clearWaveforms:)];
  _proxyButton =
    [VEDialogLayout pushButtonWithTitle: _(@"Remove Proxies")
                                 target: self
                                 action: @selector(removeProxies:)];
  NSString *help =
    _(@"Frees the space on the disk. Your media and your project stay as they are.");
  [_thumbnailButton setToolTip: help];
  [_waveformButton setToolTip: help];
  [_proxyButton setToolTip:
    _(@"Frees the space on the disk. Your videos stay as they are and are shown from their own files again.")];

  [layout addFullWidthView: [VEDialogLayout noteWithString:
    _(@"Thumbnails and waveforms of your media are cached so that they appear at once. They are made again when needed.")
    width: width]];
  [layout addRowWithLabel: _(@"Thumbnails:")
                 controls: @[ _thumbnailSize, _thumbnailButton ]];
  [layout addRowWithLabel: _(@"Waveforms:")
                 controls: @[ _waveformSize, _waveformButton ]];
  [layout addRowWithLabel: _(@"Proxies:")
                 controls: @[ _proxySize, _proxyButton ]];
  VEProxyManager *manager = [VEProxyManager sharedManager];
  [layout addFullWidthView: [VEDialogLayout noteWithString:
    [NSString stringWithFormat:
      _(@"Proxies that no project has used for %d days are removed, and the ones longest unused when all take more than %@. Removed proxies are made again when a project that needs them is opened."),
      manager.daysKept,
      [NSByteCountFormatter stringFromByteCount: manager.limitBytes
                      countStyle: NSByteCountFormatterCountStyleFile]]
    width: width]];
}

- (void)show:(long long)bytes in:(NSTextField *)label
      button:(NSButton *)button
{
  [label setStringValue: bytes == 0 ? _(@"Empty")
    : [NSByteCountFormatter stringFromByteCount: bytes
                      countStyle: NSByteCountFormatterCountStyleFile]];
  [button setEnabled: bytes > 0];
}

- (void)load
{
  [self show: [[VEThumbnailCache sharedCache].folderSize bytes]
          in: _thumbnailSize button: _thumbnailButton];
  [self show: [[VEWaveformCache sharedCache].folderSize bytes]
          in: _waveformSize button: _waveformButton];
  [self show: [[VEProxyManager sharedManager].folderSize bytes]
          in: _proxySize button: _proxyButton];
}

- (void)sizeDidChange:(NSNotification *)notification
{
  (void)notification;
  if ([[_proxyButton window] isVisible])
    [self load];
}

- (void)clearThumbnails:(id)sender
{
  (void)sender;
  [[VEThumbnailCache sharedCache] clearCache];
  [self load];
}

- (void)clearWaveforms:(id)sender
{
  (void)sender;
  [[VEWaveformCache sharedCache] clearCache];
  [self load];
}

- (void)removeProxies:(id)sender
{
  (void)sender;
  [[VEProxyManager sharedManager] removeAllProxies];
  [self load];
}

@end
