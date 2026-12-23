/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMixerPanel.h"

#import "VideoDocument.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VECommandStack.h"
#import "VETrackStateCommand.h"
#import "TimelineController.h"
#import "VEDialogLayout.h"
#import "AppearanceMetrics.h"

static const CGFloat kPanelWidth = 460.0;

@implementation VEMixerPanel

+ (instancetype)sharedPanel
{
  static VEMixerPanel *shared = nil;
  if (shared == nil)
    shared = [[VEMixerPanel alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _rows = [NSMutableArray new];
      _window = [[NSPanel alloc]
        initWithContentRect: NSMakeRect(0, 0, kPanelWidth, 200)
                  styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                    backing: NSBackingStoreBuffered
                      defer: YES];
      [_window setTitle: _(@"Mixer")];
      [_window setReleasedWhenClosed: NO];
      /* A panel, so that Escape closes it; it stays when another application
       * comes to the front. */
      [_window setHidesOnDeactivate: NO];
    }
  return self;
}

- (void)dealloc
{
  [_rows release];
  [_window release];
  [super dealloc];
}

- (NSArray<VETrack *> *)tracks
{
  return _document.project.timeline.tracks ?: @[];
}

/* Built from scratch whenever the project or its tracks change: a mixer
 * with a row that no longer belongs to a track is worse than none. */
- (void)rebuild
{
  [_window setDefaultButtonCell: nil];
  [_rows removeAllObjects];

  NSView *content =
    [[NSView alloc] initWithFrame: NSMakeRect(0, 0, kPanelWidth, 200)];
  [_window setContentView: content];
  [content release];

  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: content
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: 60];

  NSArray<VETrack *> *tracks = [self tracks];
  if ([tracks count] == 0)
    [layout addCaption:
      [VEDialogLayout labelWithString: _(@"No project is open.")]];

  /* Column headings, so the two sliders of a row say what they set. The
   * layout spaces labels differently from sliders; they are moved over
   * their columns once the first row is placed. */
  NSTextField *volumeHeading = nil;
  NSTextField *balanceHeading = nil;
  if ([tracks count] > 0)
    {
      volumeHeading = [VEDialogLayout labelWithString: _(@"Volume")];
      balanceHeading = [VEDialogLayout labelWithString: _(@"Balance")];
      [layout addRowWithLabel: nil
                     controls: @[ volumeHeading, balanceHeading ]];
    }

  NSInteger index = 0;
  for (VETrack *track in tracks)
    {
      NSSlider *gain = [VEDialogLayout sliderWithWidth: 130
                                              minValue: 0.0
                                              maxValue: 2.0];
      [gain setDoubleValue: track.gain];
      [gain setTag: index];
      [gain setTarget: self];
      [gain setAction: @selector(gainChanged:)];

      NSSlider *pan = [VEDialogLayout sliderWithWidth: 90
                                             minValue: -1.0
                                             maxValue: 1.0];
      [pan setDoubleValue: track.pan];
      [pan setTag: index];
      [pan setTarget: self];
      [pan setAction: @selector(panChanged:)];
      [gain setToolTip: 
        _(@"Track gain: makes everything on the track louder or quieter, on top "
          @"of the volume of each clip")];
      [pan setToolTip:
        _(@"Pan: moves the sound of the track towards the left or the right "
          @"speaker")];

      NSButton *mute = [VEDialogLayout checkboxWithTitle: @"M"
                                                  target: self
                                                  action: @selector(muteChanged:)];
      [mute setState: track.muted ? NSOnState : NSOffState];
      [mute setTag: index];
      [mute setToolTip:
        _(@"Mute: silences this track, in the exported film too")];

      NSButton *solo = [VEDialogLayout checkboxWithTitle: @"S"
                                                  target: self
                                                  action: @selector(soloChanged:)];
      [solo setState: track.soloed ? NSOnState : NSOffState];
      [solo setTag: index];
      [solo setToolTip:
        _(@"Solo: only this track and others set to solo are heard")];

      [layout addRowWithLabel:
                [_document.project.timeline nameForTrack: track]
                     controls: @[ gain, pan, mute, solo ]];
      [_rows addObject: @{ @"gain": gain, @"pan": pan }];
      index++;
    }
  if ([_rows count] > 0)
    {
      NSView *gain = _rows[0][@"gain"];
      NSView *pan = _rows[0][@"pan"];
      [volumeHeading setFrameOrigin: NSMakePoint(
        NSMidX([gain frame]) - NSWidth([volumeHeading frame]) / 2,
        NSMinY([volumeHeading frame]))];
      [balanceHeading setFrameOrigin: NSMakePoint(
        NSMidX([pan frame]) - NSWidth([balanceHeading frame]) / 2,
        NSMinY([balanceHeading frame]))];
    }

  NSButton *closeButton =
    [VEDialogLayout pushButtonWithTitle: _(@"Close")
                                 target: self
                                 action: @selector(close:)];
  [closeButton setKeyEquivalent: @"\r"];
  [layout finishInWindow: _window buttons: @[ closeButton ]];
  [layout release];
}

- (VETrack *)trackForSender:(id)sender
{
  NSArray<VETrack *> *tracks = [self tracks];
  NSInteger index = [sender tag];
  if (index < 0 || index >= (NSInteger) [tracks count])
    return nil;
  return tracks[index];
}

/* Every change is a command, so the mix can be taken back and the
 * project knows it has something to save. */
- (void)applyToTrack:(VETrack *)track
                name:(NSString *)name
            mutation:(void (^)(VETrack *))mutation
{
  if (track == nil || _document == nil)
    return;
  VETrackStateCommand *cmd =
    [[VETrackStateCommand alloc]
        initWithTimeline: _document.project.timeline
                 trackID: track.uniqueID
                    name: name
                mutation: mutation];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [_document.timelineController syncEngineWithTimeline];
}

- (void)gainChanged:(id)sender
{
  double value = [sender doubleValue];
  [self applyToTrack: [self trackForSender: sender]
                name: _(@"Track Gain")
            mutation: ^(VETrack *track) { track.gain = value; }];
}

- (void)panChanged:(id)sender
{
  double value = [sender doubleValue];
  [self applyToTrack: [self trackForSender: sender]
                name: _(@"Track Pan")
            mutation: ^(VETrack *track) { track.pan = value; }];
}

- (void)muteChanged:(id)sender
{
  BOOL muted = ([sender state] == NSOnState);
  [self applyToTrack: [self trackForSender: sender]
                name: muted ? _(@"Mute Track") : _(@"Unmute Track")
            mutation: ^(VETrack *track) { track.muted = muted; }];
}

- (void)soloChanged:(id)sender
{
  BOOL soloed = ([sender state] == NSOnState);
  [self applyToTrack: [self trackForSender: sender]
                name: soloed ? _(@"Solo Track") : _(@"Unsolo Track")
            mutation: ^(VETrack *track) { track.soloed = soloed; }];
}

- (void)close:(id)sender
{
  (void)sender;
  [_window orderOut: nil];
}

- (void)showForDocument:(VideoDocument *)document
{
  _document = document;
  [self rebuild];
  [_window center];
  [_window makeKeyAndOrderFront: nil];
}

- (NSWindow *)window
{
  return _window;
}

@end
