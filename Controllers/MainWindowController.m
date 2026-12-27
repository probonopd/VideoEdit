/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MainWindowController.h"
#import "VEAgentStatusView.h"
#import "MainWindowController+Validation.h"
#import "VEClipMenu.h"
#import "VEErrorPanel.h"
#import "VEGlossary.h"
#import "AppearanceMetrics.h"
#import "VEIcon.h"

#import <objc/message.h>
#import "VEMediaBrowserView.h"
#import "VEMediaLibraryPane.h"
#import "VEMediaAsset.h"
#import "ViewerController.h"
#import "VEBuildOptions.h"
#if VE_SPEECH
#import "VETranscriptController.h"
#endif
#import "VETimelineView.h"
#import "VETimelineLayout.h"
#import "VETimeline.h"
#import "VEProject.h"
#import "InspectorController.h"
#import "MediaLibraryController.h"
#import "TimelineController+Adding.h"
#import "ExportPanel.h"
#import "TitlePanel.h"
#import "TransitionPicker.h"
#import "VEClip.h"
#import "VETimeRange.h"
#import "VEEditingCommands.h"
#import "VEAssetCommands.h"
#import "VEClipStateCommand.h"
#import "VECommandStack.h"
#import "VideoDocument.h"
#import "VEExportSettings.h"
#import "VEImportQueue.h"
#import "VEViewerFrameView.h"
#import "VECommandUndoManager.h"

@interface MainWindowController () <VEMediaBrowserViewDelegate, VETimelineViewDelegate, NSToolbarDelegate, NSTextFieldDelegate, NSSplitViewDelegate>

@property (nonatomic, retain) VEMediaBrowserView *mediaBrowser;
@property (nonatomic, retain) ViewerController *viewerController;
@property (nonatomic, retain) VETimelineView *timelineView;
@property (nonatomic, retain) VETimelineLayout *timelineLayout;
@property (nonatomic, retain) NSWindow *mainWindow;
@property (nonatomic, retain) NSToolbar *toolbar;
@property (nonatomic, retain) NSSplitView *mainSplitView;
@property (nonatomic, retain) NSSplitView *contentSplitView;
@property (nonatomic, retain) NSView *inspectorPanel;
@property (nonatomic, retain) NSView *timelineArea;
@property (nonatomic, assign) InspectorController *inspectorController;
@property (nonatomic, assign) MediaLibraryController *mediaLibraryController;
@property (nonatomic, assign) TimelineController *timelineController;
@property (nonatomic, assign, getter=isInspectorVisible) BOOL inspectorVisible;
@property (nonatomic, retain) NSPopover *searchPopover;
@property (nonatomic, retain) NSSearchField *searchField;
@property (nonatomic, retain) NSSlider *zoomSlider;
@property (nonatomic, retain) NSToolbarItem *playToolbarItem;
@property (nonatomic, retain) NSToolbarItem *snapToolbarItem;
@property (nonatomic, assign) double currentGridInterval;
@property (nonatomic, retain) VECommandUndoManager *commandUndoManager;

- (void)importMedia:(id)sender;
- (void)zoomIn:(id)sender;
- (void)zoomOut:(id)sender;
- (void)zoomSliderChanged:(id)sender;
- (void)toggleSnapping:(id)sender;
- (void)setGridInterval:(id)sender;
- (void)setSafeAreaMode:(id)sender;

@end

static void *VESnappingObservationContext = &VESnappingObservationContext;

/* About the height of a title bar. */
static const CGFloat kCascade = 22.0;
/* No pane gets smaller than what makes sense of it. */
static const CGFloat kLeastPictureWidth = 340.0;
static const CGFloat kLeastPictureHeight = 220.0;
static const CGFloat kLeastLibraryWidth = 220.0;
static const CGFloat kLeastTimelineHeight = 150.0;
static const NSSize kLeastContentSize = { 900.0, 500.0 };
/* A turn of the wheel moves by half a track. */
static const CGFloat kTimelineLineScroll = 24.0;

@implementation MainWindowController

#if VE_SPEECH
@synthesize transcriptController = _transcriptController;
#endif

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _timelineLayout = [[VETimelineLayout alloc] init];
      _viewerController = [[ViewerController alloc] init];
      /* The Play item has to follow playback however it starts or stops,
       * not only when it is clicked itself. */
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(viewerPlaybackStateDidChange:)
               name: VEViewerPlaybackStateDidChangeNotification
             object: _viewerController];
      _mediaBrowser = [[VEMediaBrowserView alloc]
        initWithFrame: NSMakeRect(0, 0, 200, 400)];
      _mediaBrowser.delegate = self;
      /* VETimelineView is created lazily in buildWindowContent to avoid
         heap corruption from premature dealloc during startup. */
      _inspectorVisible = YES;
      _currentGridInterval = 0.0;
    }
  return self;
}

- (void)dealloc
{
  /* The window and the views in it can outlive this controller: the window is
   * not released before the last autorelease pool that saw it drains, and X
   * keeps delivering resize events to it until then. Every back pointer this
   * controller handed out therefore has to go before the controller does, or
   * a resize still asks a freed object how to lay the panes out. */
  [_mainWindow setDelegate: nil];
  [_contentSplitView setDelegate: nil];
  [_mainSplitView setDelegate: nil];
  [_toolbar setDelegate: nil];
  _mediaBrowser.delegate = nil;
  _timelineView.delegate = nil;
  _searchField.delegate = nil;
  [_searchField setTarget: nil];
  [[NSNotificationCenter defaultCenter]
    removeObserver: self
              name: VEViewerPlaybackStateDidChangeNotification
            object: _viewerController];
  [_timelineView removeObserver: self forKeyPath: @"snappingEnabled"];
  /* A toolbar left on the window is released by the window itself, so its
   * teardown would run from inside -[NSWindow dealloc]; the toolbar then asks
   * the shared validation center to forget it, and that collects the windows
   * it still knows into an autoreleased array, retaining the half-deallocated
   * window and releasing it again when the pool drains. Taking the toolbar off
   * while the window is still alive keeps that out of the window's dealloc. */
  [_mainWindow setToolbar: nil];

#if VE_SPEECH
  [_transcriptController stop];
  [_transcriptController release];
#endif
  [_mediaBrowser release];
  [_viewerController release];
  [_timelineView release];
  [_snapToolbarItem release];
  [_timelineLayout release];
  [_mainWindow release];
  [_toolbar release];
  [_mainSplitView release];
  [_contentSplitView release];
  [_inspectorPanel release];
  [_timelineArea release];
  [_searchPopover release];
  [_searchField release];
  [_commandUndoManager release];
  [super dealloc];
}

- (NSUndoManager *)windowWillReturnUndoManager:(NSWindow *)window
{
  (void)window;
  if (_commandUndoManager == nil)
    _commandUndoManager =
      [[VECommandUndoManager alloc] initWithCommandStack: _veDocument.commandStack
                                                  target: _timelineController
                                             afterChange: @selector(refreshAfterModelChange:)];
  return _commandUndoManager;
}

- (VETimelineView *)timelineView
{
  if (_timelineView == nil)
    {
      _timelineView = [[VETimelineView alloc] initWithFrame: NSZeroRect];
      _timelineView.delegate = self;
      _timelineView.layout = _timelineLayout;
      /* Snapping is also toggled by the timeline's own keys, so observe
       * the property rather than hooking each toggle path. */
      [_timelineView addObserver: self
                      forKeyPath: @"snappingEnabled"
                         options: 0
                         context: VESnappingObservationContext];
    }
  return _timelineView;
}

- (void)setInspectorController:(InspectorController *)controller
{
  _inspectorController = controller;
  [[NSNotificationCenter defaultCenter]
    addObserver: controller
       selector: @selector(playheadDidMove:)
           name: VETimelinePlayheadDidMoveNotification
         object: self.timelineView];
}

- (void)setMediaLibraryController:(MediaLibraryController *)controller
{
  _mediaLibraryController = controller;
  if (_mediaBrowser != nil && controller != nil)
    [controller setBrowserView: _mediaBrowser];
}

- (void)setTimelineController:(TimelineController *)controller
{
  _timelineController = controller;
  _veDocument = controller.document;
  if (_timelineView != nil && controller != nil)
    {
      [controller setTimelineView: _timelineView];
      _timelineView.project = _veDocument.project;
    }
}

/* The window is built in code rather than loaded from a nib, so
 * NSWindowController never marks it loaded by itself; without this the title
 * would not follow the document's name when it is opened, saved or renamed. */
- (BOOL)isWindowLoaded
{
  return _mainWindow != nil;
}

- (BOOL)coversTitleOfProjectAt:(NSPoint)topLeft
{
  for (NSWindow *window in [NSApp windows])
    if (window != _mainWindow && [window isVisible]
        && [[window windowController] isKindOfClass:
             [MainWindowController class]]
        && fabs(NSMinX([window frame]) - topLeft.x) < kCascade - 1.0
        && fabs(NSMaxY([window frame]) - topLeft.y) < kCascade - 1.0)
      return YES;
  return NO;
}

/* In the middle, and beside the projects that are open, down to the right,
 * so that the title of each stays in sight. Where the screen ends it goes
 * on at its upper edge, further to the right each time. On a small screen
 * the window is smaller, so that all of it is seen and others have room. */
- (void)placeWindow
{
  NSRect screen = [[_mainWindow screen] visibleFrame];
  NSRect frame = [_mainWindow frame];
  NSSize least = [_mainWindow minSize];
  NSSize size = NSMakeSize(
    MAX(least.width, MIN(NSWidth(frame), NSWidth(screen) - 3 * kCascade)),
    MAX(least.height, MIN(NSHeight(frame), NSHeight(screen) - 3 * kCascade)));
  if (!NSEqualSizes(size, frame.size))
    [_mainWindow setFrame: NSMakeRect(NSMinX(frame), NSMinY(frame),
                                      floor(size.width), floor(size.height))
                  display: NO];
  [_mainWindow center];
  frame = [_mainWindow frame];
  int columns = 0;
  BOOL fits = NSWidth(frame) + kCascade <= NSWidth(screen)
              && NSHeight(frame) + kCascade <= NSHeight(screen);
  NSPoint topLeft = NSMakePoint(NSMinX(frame), NSMaxY(frame));
  /* With more projects than there are places, two share one after all. */
  for (int tries = 0; tries < 50 && [self coversTitleOfProjectAt: topLeft];
       tries++)
    {
      topLeft.x += kCascade;
      topLeft.y -= kCascade;
      if (fits && (topLeft.x + NSWidth(frame) > NSMaxX(screen)
                   || topLeft.y - NSHeight(frame) < NSMinY(screen)))
        topLeft = NSMakePoint(NSMinX(screen) + kCascade * columns++,
                              NSMaxY(screen));
    }
  [_mainWindow setFrameOrigin:
    NSMakePoint(topLeft.x, topLeft.y - NSHeight(frame))];
}

- (void)showWindow:(id)sender
{
  BOOL isNew = _mainWindow == nil;
  if (isNew)
    {
      _mainWindow = [[NSWindow alloc]
        initWithContentRect: NSMakeRect(0, 0, 1200, 760)
                  styleMask: (NSTitledWindowMask | NSClosableWindowMask
                              | NSMiniaturizableWindowMask | NSResizableWindowMask)
                    backing: NSBackingStoreBuffered
                      defer: NO];
      /* NSDocumentController -currentDocument finds the document through
       * the main window's controller, and untargeted menu actions reach us
       * through the responder chain only once we own the window. */
      [self setWindow: _mainWindow];
      [self synchronizeWindowTitleWithDocumentName];
      /* Only a window that is released when closed tells its document that
       * it is gone. The window controller holds one more reference across
       * the close, and this one is given back in -dealloc. */
      [_mainWindow setReleasedWhenClosed: YES];
      /* NSWindow answers Edit > Undo itself with the undo manager its
       * delegate returns; ours routes that to the command stack. */
      [_mainWindow setDelegate: self];
      [_mainWindow setContentMinSize: kLeastContentSize];
      [self setupToolbar];
      [self buildWindowContent];
      [_mainWindow setInitialFirstResponder: _timelineView];
      [self placeWindow];
    }
  [_mainWindow makeKeyAndOrderFront: sender];
  [self layoutContentStrips];
  if (isNew)
    {
      [self showAllTracks];
    }
}

/* A theme can draw scrollers higher than the toolkit reckons, and a film
 * whose tracks all but fit would get a scroller for two pixels. */
- (void)showAllTracks
{
  CGFloat missing = [_timelineLayout contentHeight]
    - NSHeight([[[self.timelineView enclosingScrollView] contentView] bounds]);
  if (missing > 0.0)
    {
      NSSize size = [_timelineArea frame].size;
      size.height += missing;
      [_timelineArea setFrameSize: size];
      [_mainSplitView adjustSubviews];
    }
}

/* The content view does not always get the size asked for - the theme and
 * the window manager have their say, and it is only final once the window
 * is up - so the first layout is made from the size the content really
 * has, the same way every later one is. */
- (void)layoutContentStrips
{
  [_mainSplitView setFrame: [[_mainWindow contentView] bounds]];
}

- (void)windowDidResize:(NSNotification *)notification
{
  (void)notification;
  [self layoutContentStrips];
}

- (void)setupToolbar
{
  _toolbar = [[NSToolbar alloc] initWithIdentifier: @"VideoEditToolbar"];
  [_mainWindow setToolbar: _toolbar];

  [_toolbar setDelegate: self];
}

- (void)buildWindowContent
{
  NSView *content = _mainWindow.contentView;
  NSRect contentBounds = [content bounds];

  /* The rows come from the project's tracks, so the timeline needs its
   * project before the strip can be sized. */
  VETimelineView *timeline = self.timelineView;
  if (_timelineController != nil)
    {
      [_timelineController setTimelineView: timeline];
      timeline.project = _veDocument.project;
    }

  /* Tracks added later scroll vertically instead of growing the strip. */
  CGFloat timelineHeight = [_timelineLayout contentHeight];
  NSSize timelineFrameSize =
    [NSScrollView frameSizeForContentSize: NSMakeSize(contentBounds.size.width,
                                                      timelineHeight)
                     hasHorizontalScroller: YES
                       hasVerticalScroller: YES
                                borderType: NSNoBorder];
  /* Zoom belongs next to what it zooms, not in the top toolbar a whole
   * window-height away from the timeline it controls. */
  CGFloat zoomStripHeight = METRICS_BUTTON_HEIGHT + METRICS_SPACE_8;
  CGFloat timelineAreaHeight = timelineFrameSize.height + zoomStripHeight;
  CGFloat mainAreaHeight =
    MAX(kLeastPictureHeight, contentBounds.size.height - timelineAreaHeight);

  CGFloat browserWidth = 250;
  NSView *inspector = [_inspectorController panel];
  /* The inspector lays out its rows for its own fixed width. */
  CGFloat inspectorWidth = NSWidth([inspector frame]);
  CGFloat viewerWidth = contentBounds.size.width - browserWidth - inspectorWidth;

  _mainSplitView = [[NSSplitView alloc] initWithFrame: contentBounds];
  [_mainSplitView setVertical: NO];
  [_mainSplitView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [_mainSplitView setDelegate: self];
  [_mainSplitView setDimpleImage: nil resetDividerThickness: NO];

  _contentSplitView = [[NSSplitView alloc] initWithFrame:
    NSMakeRect(0, 0, contentBounds.size.width, mainAreaHeight)];
  [_contentSplitView setVertical: YES];
  [_contentSplitView setAutoresizingMask: NSViewHeightSizable | NSViewWidthSizable];
  [_contentSplitView setDelegate: self];
  /* The dimple is wider than the divider and would be cut off. */
  [_contentSplitView setDimpleImage: nil resetDividerThickness: NO];

  VEMediaBrowserView *browser = self.mediaBrowser;
  VEMediaLibraryPane *library = [[[VEMediaLibraryPane alloc]
    initWithBrowser: browser
              frame: NSMakeRect(0, 0, browserWidth, mainAreaHeight)]
    autorelease];
  [library setAutoresizingMask: NSViewHeightSizable];

  NSView *viewer = [self.viewerController view];
  [viewer setFrame: NSMakeRect(browserWidth, 0, viewerWidth, mainAreaHeight)];
  [viewer setAutoresizingMask: NSViewHeightSizable];

  _inspectorPanel = [[NSView alloc] initWithFrame:
    NSMakeRect(0, 0, inspectorWidth, mainAreaHeight)];
  [_inspectorPanel setAutoresizingMask: NSViewHeightSizable];
  [inspector setFrame: [_inspectorPanel bounds]];
  [_inspectorPanel addSubview: inspector];

#if VE_SPEECH
  _transcriptController =
    [[VETranscriptController alloc] initWithDocument: _veDocument];
  [_contentSplitView addSubview:
    [_transcriptController paneWithLibrary: library browser: browser]];
#else
  [_contentSplitView addSubview: library];
#endif
  [_contentSplitView addSubview: viewer];
  [_contentSplitView addSubview: _inspectorPanel];

  [content addSubview: _mainSplitView];
  [_mainSplitView addSubview: _contentSplitView];
  _timelineArea = [[NSView alloc] initWithFrame:
    NSMakeRect(0, 0, contentBounds.size.width, timelineAreaHeight)];
  [_mainSplitView addSubview: _timelineArea];

  /* Only the height comes from the content size: the vertical scroller
   * takes its width from the content, not from outside the window. */
  NSScrollView *timelineScrollView =
    [[NSScrollView alloc] initWithFrame:
      NSMakeRect(0, 0, contentBounds.size.width, timelineFrameSize.height)];
  [timelineScrollView setHasHorizontalScroller: YES];
  [timelineScrollView setHasVerticalScroller: YES];
  [timelineScrollView setAutohidesScrollers: YES];
  [timelineScrollView setBackgroundColor: [NSColor windowBackgroundColor]];
  [timelineScrollView setAutoresizingMask:
    NSViewWidthSizable | NSViewHeightSizable];
  [timelineScrollView setVerticalLineScroll: kTimelineLineScroll];

  [timeline setFrame: NSMakeRect(0, 0, contentBounds.size.width, timelineHeight)];
  [timeline setAutoresizingMask: NSViewNotSizable];
  [timelineScrollView setDocumentView: timeline];
  [_timelineArea addSubview: timelineScrollView];
  [timelineScrollView release];

  [self buildZoomStripAtY: timelineFrameSize.height
                     width: contentBounds.size.width
                    height: zoomStripHeight
                        in: _timelineArea];
  [_mainSplitView adjustSubviews];
}

/* Right-aligned, the way a timeline's own zoom sits in other editors:
 * out, the level, in, reading left to right from smaller to larger. */
- (void)buildZoomStripAtY:(CGFloat)y
                     width:(CGFloat)width
                    height:(CGFloat)height
                        in:(NSView *)area
{
  NSView *strip = [[NSView alloc] initWithFrame: NSMakeRect(0, y, width, height)];
  [strip setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];

  CGFloat buttonWidth = METRICS_BUTTON_HEIGHT;
  CGFloat sliderWidth = 120;
  CGFloat gap = 4;
  CGFloat controlY = (height - METRICS_BUTTON_HEIGHT) / 2;

  CGFloat zoomInX = width - METRICS_SPACE_8 - buttonWidth;
  CGFloat sliderX = zoomInX - gap - sliderWidth;
  CGFloat zoomOutX = sliderX - gap - buttonWidth;

  NSButton *zoomOutButton = [[NSButton alloc] initWithFrame:
    NSMakeRect(zoomOutX, controlY, buttonWidth, METRICS_BUTTON_HEIGHT)];
  [zoomOutButton setButtonType: NSMomentaryLightButton];
  [zoomOutButton setBordered: NO];
  [zoomOutButton setTitle: @""];
  [zoomOutButton setImage: [VEIcon buttonIconNamed: @"zoomout"]];
  [zoomOutButton setImagePosition: NSImageOnly];
  [zoomOutButton setToolTip: _(@"Zoom out of the timeline")];
  [zoomOutButton setTarget: self];
  [zoomOutButton setAction: @selector(zoomOut:)];
  [zoomOutButton setAutoresizingMask: NSViewMinXMargin];
  [strip addSubview: zoomOutButton];
  [zoomOutButton release];

  NSSlider *slider = [[NSSlider alloc] initWithFrame:
    NSMakeRect(sliderX, controlY, sliderWidth, METRICS_BUTTON_HEIGHT)];
  slider.minValue = 2.0;
  slider.maxValue = 1000.0;
  slider.doubleValue = _timelineLayout.pixelsPerSecond;
  slider.target = self;
  slider.action = @selector(zoomSliderChanged:);
  slider.continuous = YES;
  [slider setToolTip: _(@"Drag to zoom the timeline")];
  [slider setAutoresizingMask: NSViewMinXMargin];
  _zoomSlider = slider;
  [strip addSubview: slider];
  [slider release];

  NSButton *zoomInButton = [[NSButton alloc] initWithFrame:
    NSMakeRect(zoomInX, controlY, buttonWidth, METRICS_BUTTON_HEIGHT)];
  [zoomInButton setButtonType: NSMomentaryLightButton];
  [zoomInButton setBordered: NO];
  [zoomInButton setTitle: @""];
  [zoomInButton setImage: [VEIcon buttonIconNamed: @"zoomin"]];
  [zoomInButton setImagePosition: NSImageOnly];
  [zoomInButton setToolTip: _(@"Zoom into the timeline")];
  [zoomInButton setTarget: self];
  [zoomInButton setAction: @selector(zoomIn:)];
  [zoomInButton setAutoresizingMask: NSViewMinXMargin];
  [strip addSubview: zoomInButton];
  [zoomInButton release];

  VEAgentStatusView *agentStatus = [[VEAgentStatusView alloc] initWithFrame:
    NSMakeRect(METRICS_SPACE_8, 0, zoomOutX - 2 * METRICS_SPACE_8, height)];
  [agentStatus setAutoresizingMask: NSViewWidthSizable];
  [strip addSubview: agentStatus];
  [agentStatus release];

  [area addSubview: strip];
  [strip release];
}

#pragma mark - NSSplitViewDelegate

/* NSSplitView shares a change of width out among all panes and rounds each
 * share, so a window made wider and back left the panes a pixel off, and
 * the viewer's rows moved. Editors keep their side panes as the user sized
 * them and let the picture take the change. A hidden pane waits beside the
 * others, out of sight, and keeps its width. */
- (void)splitView:(NSSplitView *)splitView
  resizeSubviewsWithOldSize:(NSSize)oldSize
{
  (void)oldSize;
  if (splitView == _mainSplitView)
    {
      [self layoutMainSplitView];
      return;
    }
  NSArray *panes = [splitView subviews];
  NSView *viewer = [self.viewerController view];
  NSRect bounds = [splitView bounds];
  CGFloat available = NSWidth(bounds) + [splitView dividerThickness];
  CGFloat sides = 0;
  for (NSView *pane in panes)
    {
      if ([pane isHidden])
        continue;
      available -= [splitView dividerThickness];
      if (pane != viewer)
        sides += NSWidth([pane frame]);
    }
  /* Only a window narrower than both side panes squeezes them. */
  CGFloat sideScale = sides > available ? available / sides : 1;
  CGFloat x = 0;
  for (NSView *pane in panes)
    {
      if ([pane isHidden])
        {
          [pane setFrame: NSMakeRect(NSWidth(bounds)
                                       + [splitView dividerThickness], 0,
                                     NSWidth([pane frame]),
                                     NSHeight(bounds))];
          continue;
        }
      CGFloat width = pane == viewer
        ? MAX(0, available - sides * sideScale)
        : floor(NSWidth([pane frame]) * sideScale);
      [pane setFrame: NSMakeRect(x, 0, width, NSHeight(bounds))];
      x += width + [splitView dividerThickness];
    }
}

/* The timeline keeps its height and the picture takes the change, down to
 * its least height; only then does the timeline give way. */
- (void)layoutMainSplitView
{
  NSSize size = [_mainSplitView bounds].size;
  CGFloat divider = [_mainSplitView dividerThickness];
  CGFloat timeline = MAX(0.0, MIN(NSHeight([_timelineArea frame]),
                                  size.height - divider
                                  - kLeastPictureHeight));
  CGFloat picture = MAX(0.0, size.height - divider - timeline);
  [_contentSplitView setFrame: NSMakeRect(0, 0, size.width, picture)];
  [_timelineArea setFrame: NSMakeRect(0, picture + divider, size.width,
                                      timeline)];
}

/* A pane that is dragged keeps room for what is in it. */
- (CGFloat)leastLengthOfPane:(NSView *)pane
{
  if (pane == _timelineArea)
    {
      return kLeastTimelineHeight;
    }
  if (pane == _contentSplitView)
    {
      return kLeastPictureHeight;
    }
  if (pane == _inspectorPanel)
    {
      return NSWidth([[_inspectorController panel] frame]);
    }
  return pane == [self.viewerController view] ? kLeastPictureWidth
                                              : kLeastLibraryWidth;
}

- (CGFloat)splitView:(NSSplitView *)splitView
constrainMinCoordinate:(CGFloat)proposed
         ofSubviewAt:(NSInteger)offset
{
  NSView *pane = [splitView subviews][offset];
  NSRect frame = [pane frame];
  (void)proposed;
  return ([splitView isVertical] ? NSMinX(frame) : NSMinY(frame))
         + [self leastLengthOfPane: pane];
}

- (CGFloat)splitView:(NSSplitView *)splitView
constrainMaxCoordinate:(CGFloat)proposed
         ofSubviewAt:(NSInteger)offset
{
  NSView *pane = [splitView subviews][offset + 1];
  NSRect frame = [pane frame];
  (void)proposed;
  return ([splitView isVertical] ? NSMaxX(frame) : NSMaxY(frame))
         - [self leastLengthOfPane: pane] - [splitView dividerThickness];
}

#pragma mark - VEMediaBrowserViewDelegate

- (void)mediaBrowserDidChangeSelection:(id)browser
{
  NSArray<VEMediaAsset *> *selected = [browser selectedAssets];
  if ([selected count] > 0)
    [self.viewerController showAsset: selected.firstObject];
  else
    [self.viewerController showAsset: nil];
}

- (void)mediaBrowserDidRequestAddToTimeline:(id)browser
{
  [_mediaLibraryController addAssetsToTimeline: [browser selectedAssets]];
}

- (void)insertMediaAtPlayhead:(id)sender
{
  (void)sender;
  [_timelineController addAssets: [_mediaBrowser selectedAssets]
                       placement: VEAddAtPlayhead];
}

- (void)appendMediaToFilm:(id)sender
{
  (void)sender;
  [_timelineController addAssets: [_mediaBrowser selectedAssets]
                       placement: VEAddAtEnd];
}

- (void)mediaBrowser:(id)browser didDropFiles:(NSArray<NSURL *> *)fileURLs
{
  (void)browser;
  [_mediaLibraryController importFiles: fileURLs];
}

- (void)mediaBrowser:(id)browser didDropData:(NSData *)data withExtension:(NSString *)extension
{
  (void)browser;
  [_mediaLibraryController importData: data withExtension: extension];
}

- (void)mediaBrowser:(id)browser requestRenameOfAsset:(VEMediaAsset *)asset
{
  (void)browser;
  [_mediaLibraryController promptToRenameAsset: asset];
}

- (void)synchronizeClipsByAudio:(id)sender
{
  (void)sender;
  NSError *error = nil;
  if (![_timelineController synchronizeSelectedClipsByAudio: &error])
    [VEErrorPanel presentMessage: _(@"The clips could not be synchronized.")
                     explanation: [error localizedDescription]
                          detail: nil];
}

- (void)cutToAngle:(id)sender
{
  [_timelineController cutToAngle: [sender tag]];
}

- (void)renameMedia:(id)sender
{
  (void)sender;
  NSArray<VEMediaAsset *> *selected = [_mediaBrowser selectedAssets];
  if ([selected count] != 1)
    {
      NSBeep();
      return;
    }
  [_mediaLibraryController promptToRenameAsset: [selected firstObject]];
}

- (void)mediaBrowser:(id)browser requestRemovalOfAssets:(NSArray<VEMediaAsset *> *)assets
{
  (void)browser;
  (void)assets;
  [_mediaLibraryController removeSelectedAssets];
}

#pragma mark - VETimelineViewDelegate

- (void)timelineViewDidChangeSelection:(id)view
{
  (void)view;
}

- (void)timelineViewDidChangePlayhead:(id)view
{
  (void)view;
}

#pragma mark - Key-value observing

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context
{
  if (context != VESnappingObservationContext)
    {
      [super observeValueForKeyPath: keyPath
                           ofObject: object
                             change: change
                            context: context];
      return;
    }
  [self showSnappingState: [_timelineView isSnappingEnabled]
            onToolbarItem: _snapToolbarItem];
}

#pragma mark - Toolbar Actions

/* A plain image toolbar item has no on/off look, so the icon and tooltip
 * themselves carry the snapping state. */
- (void)showSnappingState:(BOOL)enabled onToolbarItem:(NSToolbarItem *)item
{
  item.image = [VEIcon toolbarIconNamed: enabled ? @"snap" : @"snap-off"];
  item.toolTip = enabled ? _(@"Clip snapping is on - click to turn it off")
                         : _(@"Clip snapping is off - click to turn it on");
}

- (void)toggleTimelinePlayback:(id)sender
{
  (void)sender;
  if (_timelineController != nil)
    [_timelineController toggleTimelinePlayback: nil];
  [_timelineView setNeedsDisplay: YES];
  [self showPlaybackStateOnToolbar];
}

- (void)viewerPlaybackStateDidChange:(NSNotification *)notification
{
  (void)notification;
  [self showPlaybackStateOnToolbar];
}

- (void)showPlaybackStateOnToolbar
{
  if (self.playToolbarItem == nil)
    return;
  BOOL playing = [_viewerController isPlaying];
  self.playToolbarItem.label = playing ? _(@"Pause") : _(@"Play");
  self.playToolbarItem.image = [VEIcon toolbarIconNamed: playing ? @"pause" : @"play"];
}

- (void)importMedia:(id)sender
{
  (void)sender;
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle: _(@"Import Media")];
  [panel setPrompt: _(@"Import")];
  [panel setCanChooseFiles: YES];
  /* A whole folder of takes can be handed over at once. */
  [panel setCanChooseDirectories: YES];
  [panel setAllowsMultipleSelection: YES];
  [panel setAllowedFileTypes: [VEImportQueue importableFileTypes]];
  /* Where films are, until another folder has been chosen once. */
  if ([[NSUserDefaults standardUserDefaults]
        objectForKey: @"NSDefaultOpenDirectory"] == nil)
    [panel setDirectory: [VEExportSettings moviesFolder]];

  NSInteger result = [panel runModal];
  if (result == NSModalResponseOK)
    {
      NSArray<NSURL *> *urls = [panel URLs];
      if ([urls count] > 0)
        [_mediaLibraryController importFiles: urls];
    }
}

- (void)addTitle:(id)sender
{
  (void)sender;
  [self showTitlePanel: nil];
}

- (void)addTransition:(id)sender
{
  (void)sender;
  [self showTransitionPicker: nil];
}

/* Timeline > Add Track items carry the track kind as their tag; an added
 * video track is an overlay layer, the storyline stays the one main track. */
- (void)addTrack:(id)sender
{
  [_timelineController addTrackOfKind: (VETrackKind) [sender tag]];
}

- (void)removeCurrentTrack:(id)sender
{
  (void)sender;
  VETrack *track = _timelineView.currentTrack;
  if (track != nil)
    [_timelineController removeTrackWithID: track.uniqueID];
}

- (void)zoomIn:(id)sender
{
  (void)sender;
  if (_timelineLayout != nil)
    {
      CGFloat current = _timelineLayout.pixelsPerSecond;
      _timelineLayout.pixelsPerSecond = current * 1.25;
      _zoomSlider.doubleValue = _timelineLayout.pixelsPerSecond;
      [_timelineView reloadData];
    }
}

- (void)zoomOut:(id)sender
{
  (void)sender;
  if (_timelineLayout != nil)
    {
      CGFloat current = _timelineLayout.pixelsPerSecond;
      _timelineLayout.pixelsPerSecond = current / 1.25;
      _zoomSlider.doubleValue = _timelineLayout.pixelsPerSecond;
      [_timelineView reloadData];
    }
}

- (void)zoomSliderChanged:(id)sender
{
  NSSlider *slider = sender;
  if (_timelineLayout != nil && slider != nil)
    {
      double zoomLevel = slider.doubleValue;
      _timelineLayout.zoomLevel = zoomLevel;
      [_timelineView reloadData];
    }
}

- (void)zoomToFitAll:(id)sender
{
  (void)sender;
  [_timelineView zoomToFitAll];
  _zoomSlider.doubleValue = _timelineLayout.pixelsPerSecond;
}

- (void)zoomToSelection:(id)sender
{
  (void)sender;
  [_timelineView zoomToSelection];
  _zoomSlider.doubleValue = _timelineLayout.pixelsPerSecond;
}

- (void)toggleSnapping:(id)sender
{
  (void)sender;
  _timelineView.snappingEnabled = !_timelineView.snappingEnabled;
}

- (void)trimStartToPlayhead:(id)sender
{
  (void)sender;
  [_timelineController trimSelectedClipEdge: VETrimEdgeLeft];
}

- (void)trimEndToPlayhead:(id)sender
{
  (void)sender;
  [_timelineController trimSelectedClipEdge: VETrimEdgeRight];
}

- (void)nudgeLeft:(id)sender
{
  (void)sender;
  [_timelineController nudgeSelectedClipsByFrames: -1];
}

- (void)nudgeRight:(id)sender
{
  (void)sender;
  [_timelineController nudgeSelectedClipsByFrames: 1];
}

- (void)toggleInspector:(id)sender
{
  (void)sender;
  _inspectorVisible = !_inspectorVisible;
  [_inspectorPanel setHidden: !_inspectorVisible];
  [self splitView: _contentSplitView
    resizeSubviewsWithOldSize: [_contentSplitView bounds].size];
  [_contentSplitView setNeedsDisplay: YES];
}

- (void)findClip:(id)sender
{
  (void)sender;
  if (_searchPopover == nil)
    {
      _searchPopover = [[NSPopover alloc] init];
      _searchPopover.behavior = NSPopoverBehaviorTransient;
      _searchPopover.contentSize = NSMakeSize(280, 36);

      NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 280, 36)];

      _searchField = [[NSSearchField alloc] initWithFrame: NSMakeRect(4, 4, 272, 28)];
      _searchField.placeholderString = _(@"Find clip by name...");
      _searchField.delegate = self;
      [_searchField setTarget: self];
      [_searchField setAction: @selector(performFind:)];
      [content addSubview: _searchField];

      NSViewController *controller = [[NSViewController alloc] init];
      [controller setView: content];
      _searchPopover.contentViewController = controller;
      [controller release];
      [content release];
    }

  [_searchPopover close];
  [_searchField setStringValue: @""];
  [_timelineView clearSearchResults];
  [_timelineView reloadData];
  /* Above the left end of what is seen of the film. A rectangle without a
   * height would stand for the whole view. */
  NSRect seen = [_timelineView visibleRect];
  [_searchPopover showRelativeToRect: NSMakeRect(NSMinX(seen), NSMinY(seen),
                                                 320, 1)
                            ofView: _timelineView
                     preferredEdge: NSMinYEdge];
  [_searchField becomeFirstResponder];
}

- (void)performFind:(id)sender
{
  NSString *query = [sender stringValue];
  if (query == nil || [query length] == 0)
    {
      [_timelineView clearSearchResults];
      [_timelineView reloadData];
      return;
    }

  NSArray<VEClip *> *matches = [_timelineController findClipWithName: query];
  NSMutableArray<NSString *> *ids = [NSMutableArray array];
  for (VEClip *clip in matches)
    [ids addObject: clip.uniqueID];

  [_timelineView setFoundClipIDs: ids];
  [_timelineView reloadData];

  if ([ids count] > 0)
    [_timelineView selectCurrentFoundClip];
}

#pragma mark - NSTextFieldDelegate

- (void)controlTextDidChange:(NSNotification *)notification
{
  if (notification.object == _searchField)
    {
      [self performFind: _searchField];
    }
}

- (void)controlTextDidEndEditing:(NSNotification *)notification
{
  if (notification.object == _searchField)
    {
      [_searchPopover close];
    }
}

- (void)setGridInterval:(id)sender
{
  NSMenuItem *item = sender;
  double interval = [item tag] / 100.0;
  _currentGridInterval = interval;
  _timelineLayout.gridInterval = interval;
  _timelineView.gridInterval = interval;
  [_timelineView setNeedsDisplay: YES];
}

- (void)setSafeAreaMode:(id)sender
{
  NSMenuItem *item = sender;
  VESafeAreaMode mode = [item tag];
  [_viewerController setSafeAreaMode: mode];
}

#pragma mark - Panel Actions

- (void)showExportPanel:(id)sender
{
  (void)sender;
  if (_veDocument == nil)
    return;
  ExportPanel *panel = [ExportPanel sharedPanel];
  panel.project = _veDocument.project;
  panel.suggestedName = [[_veDocument displayName] stringByDeletingPathExtension];
  [panel showExportPanel];
}

- (void)showTitlePanel:(id)sender
{
  (void)sender;
  TitlePanel *panel = [TitlePanel sharedPanel];
  panel.delegate = _timelineController;
  VEProjectSettings *settings = _veDocument.project.settings;
  panel.frameSize = NSMakeSize(settings.width, settings.height);
  [panel showTitlePanel];
}

- (void)showTransitionPicker:(id)sender
{
  (void)sender;
  [_timelineController chooseTransition];
}

#pragma mark - NSToolbarDelegate

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
  (void)toolbar;
  return @[
    @"Import",
    NSToolbarSeparatorItemIdentifier,
    @"Split", @"Speed", @"Title", @"Transition",
    NSToolbarSeparatorItemIdentifier,
    @"Snap",
    NSToolbarFlexibleSpaceItemIdentifier,
    @"Export", @"Inspector"
  ];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
  (void)toolbar;
  return @[
    @"Import", @"Play", @"Split", @"Speed", @"Title", @"Transition",
    @"MuteAll", @"SoloAll",
    @"Snap", @"Export", @"Inspector",
    NSToolbarSeparatorItemIdentifier,
    NSToolbarFlexibleSpaceItemIdentifier
  ];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
itemForItemIdentifier:(NSString *)itemIdentifier
willBeInsertedIntoToolbar:(BOOL)willInsert
{
  (void)toolbar;

  /* The identifier names the item for the toolbar's configuration; what
   * the user reads under the icon is its own, translated label. */
  NSDictionary *labels = @{
    @"Import": _(@"Import"), @"Play": _(@"Play"), @"Title": _(@"Title"),
    @"Split": _(@"Split"), @"Speed": _(@"Speed"),
    @"Transition": _(@"Transition"), @"Export": _(@"Export"),
    @"Snap": _(@"Snap"), @"Inspector": _(@"Inspector"),
    @"MuteAll": _(@"Mute All"), @"SoloAll": _(@"Solo All")
  };
  if (labels[itemIdentifier] == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"No toolbar item %@", itemIdentifier];
  NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier: itemIdentifier];
  item.label = labels[itemIdentifier];
  item.target = self;

  if ([itemIdentifier isEqualToString: @"Import"])
    {
      item.action = @selector(importMedia:);
      item.paletteLabel = _(@"Import Media");
      item.toolTip = _(@"Import media files into the library");
      item.image = [VEIcon toolbarIconNamed: @"import"];
    }
  else if ([itemIdentifier isEqualToString: @"Play"])
    {
      item.action = @selector(toggleTimelinePlayback:);
      item.paletteLabel = _(@"Play / Pause");
      item.toolTip = _(@"Play or pause the timeline");
      item.image = [VEIcon toolbarIconNamed: @"play"];
      self.playToolbarItem = item;
    }
  else if ([itemIdentifier isEqualToString: @"Split"])
    {
      item.action = @selector(splitAtPlayhead:);
      item.paletteLabel = _(@"Split at Playhead");
      item.toolTip = [VEGlossary explanationOfTerm: _(@"Split")];
      item.image = [VEIcon toolbarIconNamed: @"split"];
    }
  else if ([itemIdentifier isEqualToString: @"Speed"])
    {
      item.action = @selector(showSpeedMenu:);
      item.paletteLabel = _(@"Speed");
      item.toolTip = [VEGlossary explanationOfTerm: _(@"Speed")];
      item.image = [VEIcon toolbarIconNamed: @"speed"];
    }
  else if ([itemIdentifier isEqualToString: @"Export"])
    {
      item.action = @selector(showExportPanel:);
      item.paletteLabel = _(@"Export...");
      item.toolTip = _(@"Save the film as a video file");
      item.image = [VEIcon toolbarIconNamed: @"export"];
    }
  else if ([itemIdentifier isEqualToString: @"Title"])
    {
      item.action = @selector(addTitle:);
      item.paletteLabel = _(@"Add Title");
      item.toolTip = _(@"Add a title clip to the timeline");
      item.image = [VEIcon toolbarIconNamed: @"title"];
    }
  else if ([itemIdentifier isEqualToString: @"Transition"])
    {
      item.action = @selector(addTransition:);
      item.paletteLabel = _(@"Add Transition");
      item.toolTip = [VEGlossary explanationOfTerm: _(@"Transition")];
      item.image = [VEIcon toolbarIconNamed: @"transition"];
    }
  else if ([itemIdentifier isEqualToString: @"Snap"])
    {
      item.action = @selector(toggleSnapping:);
      item.paletteLabel = _(@"Snapping");
      [self showSnappingState: [self.timelineView isSnappingEnabled]
                onToolbarItem: item];
      /* Customization palette copies are never shown in the toolbar, so
       * only the inserted item needs to follow later state changes. */
      if (willInsert)
        self.snapToolbarItem = item;
    }
  else if ([itemIdentifier isEqualToString: @"Inspector"])
    {
      item.action = @selector(toggleInspector:);
      item.paletteLabel = _(@"Toggle Inspector");
      item.toolTip = _(@"Show or hide the inspector panel");
      item.image = [VEIcon toolbarIconNamed: @"inspector"];
    }
  else if ([itemIdentifier isEqualToString: @"MuteAll"])
    {
      item.action = @selector(muteAllTracks:);
      item.paletteLabel = _(@"Mute All");
      item.toolTip = _(@"Mute all tracks");
      item.image = [VEIcon toolbarIconNamed: @"mute"];
    }
  else if ([itemIdentifier isEqualToString: @"SoloAll"])
    {
      item.action = @selector(soloAllTracks:);
      item.paletteLabel = _(@"Solo All");
      item.toolTip = _(@"Turn solo on or off for all tracks");
      item.image = [VEIcon toolbarIconNamed: @"solo"];
    }

  return [item autorelease];
}

- (BOOL)validateToolbarItem:(NSToolbarItem *)item
{
  return [self reasonAgainstAction: [item action] tag: [item tag]] == nil;
}

/* The toolbar has no items with menus, so the choices are popped up where
 * the click was. */
- (void)showSpeedMenu:(id)sender
{
  (void)sender;
  NSView *content = [_mainWindow contentView];
  NSEvent *event =
    [NSEvent mouseEventWithType: NSLeftMouseDown
                       location: [_mainWindow mouseLocationOutsideOfEventStream]
                  modifierFlags: 0
                      timestamp: 0
                   windowNumber: [_mainWindow windowNumber]
                        context: nil
                    eventNumber: 0
                     clickCount: 1
                       pressure: 1.0];
  [NSMenu popUpContextMenu: [VEClipMenu speedMenuWithTarget: self]
                 withEvent: event
                   forView: content];
}

#pragma mark - Edit menu actions

- (void)handleUndo:(id)sender
{
  (void)sender;
  [_timelineController handleUndo: sender];
}

- (void)handleRedo:(id)sender
{
  (void)sender;
  [_timelineController handleRedo: sender];
}

- (void)splitAtPlayhead:(id)sender
{
  (void)sender;
  [_timelineController timelineViewDidRequestSplitAtPlayhead: nil];
}

- (void)addFreezeFrame:(id)sender
{
  (void)sender;
  [_timelineController addFreezeFrameAtPlayhead];
}

- (void)cut:(id)sender
{
  (void)sender;
  [_timelineController cutSelectedClips];
}

- (void)copy:(id)sender
{
  (void)sender;
  [_timelineController timelineViewDidRequestCopySelected: nil];
}

- (void)paste:(id)sender
{
  (void)sender;
  [_timelineController timelineViewDidRequestPaste: nil];
}

- (void)deleteSelected:(id)sender
{
  (void)sender;
  [_timelineController timelineViewDidRequestDeleteSelected: nil];
}

- (void)rippleDeleteSelected:(id)sender
{
  (void)sender;
  [_timelineController timelineViewDidRequestRippleDeleteSelected: nil];
}

- (void)selectAll:(id)sender
{
  (void)sender;
  [_timelineController timelineViewDidRequestSelectAll: nil];
}

- (void)deselectAll:(id)sender
{
  (void)sender;
  [_timelineView deselectAll];
  [_timelineController timelineViewDidChangeSelection: _timelineView];
}

- (void)duplicateSelected:(id)sender
{
  (void)sender;
  [_timelineController timelineViewDidRequestDuplicateSelected: _timelineView];
}

- (void)sortByTag:(id)sender
{
  NSInteger tag = [sender tag];
  [_mediaBrowser setSortByTag: tag];
}

- (void)replaceMedia:(id)sender
{
  (void)sender;
  VEClip *clip = [_timelineView firstSelectedClip];
  if (clip == nil || clip.isTitleClip)
    return;

  if ([_timelineView.selectedClipIDs count] != 1)
    return;

  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle: _(@"Replace Media")];
  [panel setPrompt: _(@"Replace")];
  [panel setCanChooseFiles: YES];
  [panel setCanChooseDirectories: NO];
  [panel setAllowsMultipleSelection: NO];
  [panel setAllowedFileTypes: [VEImportQueue importableFileTypes]];

  NSInteger result = [panel runModal];
  if (result != NSModalResponseOK)
    return;
  NSURL *url = [panel URL];
  if (url == nil)
    return;

  [self replaceMediaOfClipWithID: clip.uniqueID withFile: url];
}

- (void)replaceMediaOfClipWithID:(NSString *)clipID withFile:(NSURL *)url
{
  VEMediaAsset *known = [_mediaLibraryController assetForFile: [url path]];
  if (known != nil)
    {
      [_timelineController replaceMediaOfClipWithID: clipID withAsset: known];
      return;
    }
  VEImportQueue *queue = [[VEImportQueue alloc] init];
  [queue importFiles: @[ url ]
      completionHandler: ^(NSArray<VEMediaAsset *> *assets,
                           NSDictionary<NSURL *, NSError *> *errors) {
    [queue release];
    /* The project may have been closed in the meantime. */
    if (_timelineController.document == nil)
      return;
    if ([errors count] > 0)
      [_mediaLibraryController tellAboutFailures: errors
                                        imported: [assets count]];
    if ([assets count] > 0)
      [_timelineController replaceMediaOfClipWithID: clipID
                                          withAsset: [assets firstObject]];
    [_mediaLibraryController refreshBrowserAssets];
  }];
}

- (void)matchDurations:(id)sender
{
  (void)sender;
  if (_timelineView == nil || [_timelineView.selectedClipIDs count] < 2)
    return;
  [_timelineController matchDurationsForSelectedClips];
}

- (void)muteAllTracks:(id)sender
{
  (void)sender;
  [_timelineController toggleMuteOfAllTracks];
}

- (void)soloAllTracks:(id)sender
{
  (void)sender;
  [_timelineController toggleSoloOfAllTracks];
}

#pragma mark - VETimelineViewDelegate

- (void)timelineViewDidRequestUndo:(id)view
{
  (void)view;
  [self handleUndo: nil];
}

- (void)timelineViewDidRequestRedo:(id)view
{
  (void)view;
  [self handleRedo: nil];
}

- (void)timelineViewDidRequestZoomToFit:(id)view
{
  (void)view;
  [_timelineView zoomToFitAll];
}

@end
