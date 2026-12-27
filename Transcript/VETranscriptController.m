/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETranscriptController.h"
#import "VELook.h"
#import "VETranscriptController+Edits.h"

#import "AppDelegate+Speech.h"
#import "AppearanceMetrics.h"
#import "MainWindowController.h"
#import "TimelineController.h"
#import "VECommandStack.h"
#import "VEDialogLayout.h"
#import "VEFilmSpeech.h"
#import "VEMediaAsset.h"
#import "VEMediaBrowserView.h"
#import "VEProject.h"
#import "VEProject+Speech.h"
#import "VESetProjectValueCommand.h"
#import "VESpeechModelFetcher.h"
#import "VESpeechQueue.h"
#import "VESpeechRecognizer.h"
#import "VETimelineView.h"
#import "VETranscript.h"
#import "VETranscriptTexts.h"
#import "VETranscriptView.h"
#import "VideoDocument.h"
#import "ViewerController.h"

static const CGFloat kSide = 10.0;
static const CGFloat kSwitchHeight = 32.0;
static const CGFloat kSearchHeight = 30.0;
static const CGFloat kFootHeight = 28.0;
/* The line above it. */
static const CGFloat kHintHeight = 16.0;

/* Lays out its parts whenever its size changes, however that happens. */
@interface VETranscriptPane : NSView
{
@public
  VETranscriptController *_controller;   // not retained
}
@end

@interface VETranscriptController () <VETranscriptViewDelegate>
- (void)layOutPane:(VETranscriptPane *)pane;
@end

@implementation VETranscriptPane

- (BOOL)isFlipped
{
  return YES;
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
  (void)oldSize;
  [_controller layOutPane: self];
}

- (void)drawRect:(NSRect)dirtyRect
{
  [[NSColor windowBackgroundColor] setFill];
  NSRectFill(dirtyRect);
}

@end

/* What is to be said above the text: about a part that is missing, or about
 * the work in the background. */
@interface VETranscriptNotice : NSObject
{
@public
  NSString *text;
  NSString *button;
  NSString *toolTip;
  SEL action;
  /* 0 to 1, below 0 for none. */
  double progress;
}
+ (instancetype)noticeWithText:(NSString *)text;
@end

@implementation VETranscriptNotice
+ (instancetype)noticeWithText:(NSString *)text
{
  VETranscriptNotice *notice = [[VETranscriptNotice new] autorelease];
  notice->text = [text copy];
  notice->progress = -1.0;
  return notice;
}
- (void)dealloc
{
  [text release];
  [button release];
  [toolTip release];
  [super dealloc];
}
@end

@implementation VETranscriptController
{
  VideoDocument *_document;     // not retained
  VETranscriptPane *_outer;
  NSView *_library;
  NSButton *_libraryTab;
  NSButton *_transcriptTab;

  VETranscriptPane *_pane;
  NSSearchField *_search;
  NSButton *_previous;
  NSButton *_next;
  NSTextField *_notice;
  NSProgressIndicator *_progress;
  NSButton *_noticeButton;
  NSScrollView *_scroll;
  VETranscriptView *_text;
  NSTextField *_foot;
  NSTextField *_hint;
  NSPopUpButton *_actions;

  NSArray<NSValue *> *_matches;
  NSUInteger _match;
  BOOL _shown;
}

#pragma mark - Building

- (NSButton *)tabWithTitle:(NSString *)title toolTip:(NSString *)toolTip
                    action:(SEL)action
{
  NSButton *button = [[NSButton alloc] initWithFrame: NSZeroRect];
  [button setTitle: title];
  [button setButtonType: NSPushOnPushOffButton];
  [button setBezelStyle: [VELook pushButtonBezelStyle]];
  [button setFont: [NSFont systemFontOfSize: 11]];
  [button setToolTip: toolTip];
  [button setTarget: self];
  [button setAction: action];
  return [button autorelease];
}

- (NSButton *)smallButtonWithTitle:(NSString *)title
                           toolTip:(NSString *)toolTip action:(SEL)action
{
  NSButton *button = [VEDialogLayout pushButtonWithTitle: title target: self
                                                  action: action];
  [button setFont: [NSFont systemFontOfSize: 11]];
  [button setToolTip: toolTip];
  return button;
}

- (instancetype)initWithDocument:(VideoDocument *)document
{
  self = [super init];
  if (self == nil)
    return nil;
  _document = document;
  _match = NSNotFound;
  _pane = [[VETranscriptPane alloc] initWithFrame: NSMakeRect(0, 0, 250, 400)];
  _pane->_controller = self;

  _search = [[NSSearchField alloc] initWithFrame: NSZeroRect];
  [_search setPlaceholderString: TL(@"Search the transcript")];
  [_search setToolTip: TL(@"Finds words that are spoken in the film. Return "
                          @"goes on to the next place.")];
  [_search setTarget: self];
  [_search setAction: @selector(searchChanged:)];
  [_search setContinuous: YES];
  [_search setDelegate: (id)self];
  [_pane addSubview: _search];
  _previous = [self smallButtonWithTitle: @"\u2039"
    toolTip: TL(@"The place before this one")
     action: @selector(previousMatch:)];
  _next = [self smallButtonWithTitle: @"\u203a"
    toolTip: TL(@"The next place") action: @selector(nextMatch:)];
  [_pane addSubview: _previous];
  [_pane addSubview: _next];

  _notice = [VEDialogLayout transparentLabelWithString: @""];
  [_notice setFont: [NSFont systemFontOfSize: 11]];
  [[_notice cell] setWraps: YES];
  [_pane addSubview: _notice];
  _progress = [VEDialogLayout progressBarWithWidth: 100];
  [_progress setIndeterminate: NO];
  [_progress setMinValue: 0.0];
  [_progress setMaxValue: 1.0];
  [_pane addSubview: _progress];
  _noticeButton = [self smallButtonWithTitle: @"" toolTip: nil action: NULL];
  [_noticeButton setHidden: YES];
  [_pane addSubview: _noticeButton];

  _scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 250, 300)];
  [_scroll setHasVerticalScroller: YES];
  [_scroll setBorderType: NSBezelBorder];
  [_scroll setDrawsBackground: YES];
  [_scroll setBackgroundColor: [NSColor whiteColor]];
  _text = [[VETranscriptView alloc]
    initWithFrame: NSMakeRect(0, 0, 230, 300)];
  _text.delegate = self;
  [_scroll setDocumentView: _text];
  [_pane addSubview: _scroll];

  _foot = [VEDialogLayout transparentLabelWithString: @""];
  [_foot setFont: [NSFont systemFontOfSize: 10]];
  [[_foot cell] setLineBreakMode: NSLineBreakByTruncatingTail];
  [_pane addSubview: _foot];
  _hint = [VEDialogLayout transparentLabelWithString: @""];
  [_hint setFont: [NSFont systemFontOfSize: 10]];
  [[_hint cell] setLineBreakMode: NSLineBreakByTruncatingTail];
  [_pane addSubview: _hint];
  _actions = [[NSPopUpButton alloc] initWithFrame: NSZeroRect pullsDown: YES];
  [_actions setFont: [NSFont systemFontOfSize: 11]];
  [_actions setToolTip: TL(@"What can be done with the words of the film")];
  [_actions addItemWithTitle: TL(@"Speech")];
  [AppDelegate addSpeechItemsToMenu: [_actions menu]];
  [_pane addSubview: _actions];

  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver: self selector: @selector(transcriptDidChange:)
                 name: VETranscriptDidChangeNotification object: document];
  [center addObserver: self selector: @selector(workDidChange:)
                 name: VEFilmSpeechDidChangeNotification object: document];
  [center addObserver: self selector: @selector(workDidChange:)
                 name: VESpeechModelFetcherDidChangeNotification object: nil];
  return self;
}

- (void)dealloc
{
  [self stop];
  _pane->_controller = nil;
  [_pane removeFromSuperview];
  [_pane release];
  _outer->_controller = nil;
  [_outer release];
  [_search release];
  [_scroll release];
  [_text release];
  [_actions release];
  [_matches release];
  [super dealloc];
}

/* The views can outlive the project: the window goes later. */
- (void)stop
{
  if (_document == nil)
    return;
  _document = nil;
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  _text.delegate = nil;
  [_search setDelegate: nil];
  for (NSControl *control in @[ _search, _previous, _next, _noticeButton ])
    [control setTarget: nil];
  [_libraryTab setTarget: nil];
  [_transcriptTab setTarget: nil];
}

- (NSView *)paneWithLibrary:(NSView *)library
                    browser:(VEMediaBrowserView *)browser
{
  _library = library;
  _outer = [[VETranscriptPane alloc] initWithFrame: [library frame]];
  _outer->_controller = self;
  _libraryTab = [self tabWithTitle: TL(@"Media")
    toolTip: TL(@"The films, photos and sounds of this project")
     action: @selector(chooseLibrary:)];
  _transcriptTab = [self tabWithTitle: TL(@"Transcript")
    toolTip: TL(@"The words that are spoken in the film, in their order. "
                @"Click one to go there; what you select can be cut out of "
                @"the film.")
     action: @selector(chooseTranscript:)];
  [_outer addSubview: _libraryTab];
  [_outer addSubview: _transcriptTab];
  [_outer addSubview: library];
  [_outer addSubview: _pane];
  /* Both can outlive the project; its speech then knows nothing more. */
  VEFilmSpeech *speech = _document.speech;
  _document.mainWindowController.timelineView.speech = speech;
  browser.alsoFinds = ^BOOL(VEMediaAsset *asset, NSString *text) {
    return [speech isText: text saidInAsset: asset];
  };
  [[browser searchField] setToolTip:
    TL(@"Finds media by name, or by the words that are spoken in it once "
       @"its speech was recognized")];

  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver: self selector: @selector(playheadDidMove:)
                 name: VETimelinePlayheadDidMoveNotification
               object: _document.mainWindowController.timelineView];
  [self setShown: NO];
  return _outer;
}

- (VETranscriptView *)transcriptView
{
  return _text;
}

- (VideoDocument *)document
{
  return _document;
}

/* The one that is shown is the one that the selection belongs to. */
- (VETranscript *)transcript
{
  return _shown ? _text.transcript : [_document.speech transcript];
}

#pragma mark - Layout

+ (CGFloat)heightOfText:(NSString *)text font:(NSFont *)font
                  width:(CGFloat)width
{
  NSTextStorage *storage = [[[NSTextStorage alloc] initWithString: text
    attributes: @{ NSFontAttributeName: font }] autorelease];
  NSLayoutManager *manager = [[NSLayoutManager new] autorelease];
  NSTextContainer *container = [[[NSTextContainer alloc]
    initWithContainerSize: NSMakeSize(width, 1e6)] autorelease];
  [container setLineFragmentPadding: 2.0];
  [manager addTextContainer: container];
  [storage addLayoutManager: manager];
  [manager glyphRangeForTextContainer: container];
  return ceil(NSHeight([manager usedRectForTextContainer: container]));
}

- (void)layOutPane:(VETranscriptPane *)pane
{
  CGFloat width = NSWidth([pane bounds]), height = NSHeight([pane bounds]);
  if (pane == _outer)
    {
      CGFloat tab = floor((width - 2 * kSide) / 2.0);
      [_libraryTab setFrame: NSMakeRect(kSide, 6, tab, METRICS_BUTTON_HEIGHT)];
      [_transcriptTab setFrame:
        NSMakeRect(kSide + tab, 6, tab, METRICS_BUTTON_HEIGHT)];
      NSRect rest = NSMakeRect(0, kSwitchHeight, width,
                               MAX(0.0, height - kSwitchHeight));
      [_library setFrame: rest];
      [_pane setFrame: rest];
      return;
    }
  CGFloat inner = width - 2 * kSide;
  CGFloat step = 26.0;
  [_search setFrame: NSMakeRect(kSide, 4, inner - 2 * step - 6.0, 22)];
  [_previous setFrame: NSMakeRect(width - kSide - 2 * step, 5, step,
                                  METRICS_BUTTON_HEIGHT)];
  [_next setFrame: NSMakeRect(width - kSide - step, 5, step,
                              METRICS_BUTTON_HEIGHT)];
  CGFloat y = kSearchHeight + 2.0;
  if (![_notice isHidden])
    {
      CGFloat text = [VETranscriptController
        heightOfText: [_notice stringValue] font: [_notice font]
               width: inner - 4.0] + 4.0;
      [_notice setFrame: NSMakeRect(kSide, y, inner, text)];
      y += text + 4.0;
      CGFloat button = [_noticeButton isHidden]
        ? 0.0 : NSWidth([_noticeButton frame]);
      if (![_progress isHidden])
        [_progress setFrame: NSMakeRect(kSide, y + 4.0,
          inner - (button > 0.0 ? button + METRICS_SPACE_8 : 0.0), 12)];
      if (button > 0.0)
        [_noticeButton setFrame:
          NSMakeRect([_progress isHidden] ? kSide : width - kSide - button, y,
                     button, METRICS_BUTTON_HEIGHT)];
      if (button > 0.0 || ![_progress isHidden])
        y += METRICS_BUTTON_HEIGHT + 6.0;
    }
  [_scroll setFrame:
    NSMakeRect(kSide, y, inner, MAX(0.0, height - y - kFootHeight - kHintHeight))];
  [_hint setFrame: NSMakeRect(kSide, height - kFootHeight - kHintHeight + 2.0,
                              inner, 15)];
  CGFloat popup = 84.0;
  [_actions setFrame: NSMakeRect(width - kSide - popup,
                                 height - kFootHeight + 4.0, popup, 20)];
  [_foot setFrame: NSMakeRect(kSide, height - kFootHeight + 7.0,
                              inner - popup - 6.0, 15)];
}

#pragma mark - Media or transcript

- (BOOL)isShown
{
  return _shown;
}

- (void)setShown:(BOOL)shown
{
  _shown = shown;
  [_library setHidden: shown];
  [_pane setHidden: !shown];
  [_libraryTab setState: shown ? NSOffState : NSOnState];
  [_transcriptTab setState: shown ? NSOnState : NSOffState];
  if (shown)
    [self reload];
  [self layOutPane: _outer];
  [_outer setNeedsDisplay: YES];
}

- (void)chooseLibrary:(id)sender
{
  (void)sender;
  [self setShown: NO];
}

- (void)chooseTranscript:(id)sender
{
  (void)sender;
  [self showTranscript];
}

- (void)showTranscript
{
  [self setShown: YES];
  [[_text window] makeFirstResponder: _text];
}

#pragma mark - Keeping up

- (void)transcriptDidChange:(NSNotification *)notification
{
  (void)notification;
  if (_shown)
    [self reload];
  [_document.mainWindowController.timelineView setNeedsDisplay: YES];
}

- (void)workDidChange:(NSNotification *)notification
{
  (void)notification;
  if (_shown)
    [self showNotice];
}

- (void)reload
{
  _text.transcript = [_document.speech transcript];
  _text.retakes = [_text.transcript retakes];
  [self markMatches];
  [self showNotice];
  [self showCurrentWord: NO];
  [self showFoot];
}

- (void)playheadDidMove:(NSNotification *)notification
{
  (void)notification;
  if (_shown)
    [self showCurrentWord: [_document.viewerController isPlaying]];
}

/* The word that is said. It is kept in view while the film plays; otherwise
 * the user decides what is seen. */
- (void)showCurrentWord:(BOOL)reveal
{
  NSUInteger before = _text.currentIndex;
  /* What is heard during the picture at the playhead. */
  double time = [_document.timelineController playheadTime]
    + 0.5 / _document.project.settings.fps;
  _text.currentIndex = [_text.transcript indexOfItemAtTime: time];
  if (reveal && _text.currentIndex != before)
    [_text revealItem: _text.currentIndex];
}

- (void)showFoot
{
  NSArray<VETranscriptItem *> *items = _text.transcript.items;
  NSRange selection = _text.selection;
  NSString *foot = @"";
  if ([_search stringValue].length > 0)
    foot = [_matches count] == 0 ? TL(@"Not found")
      : [NSString stringWithFormat: TL(@"%lu of %lu"),
          (unsigned long)_match + 1, (unsigned long)[_matches count]];
  else if (selection.length > 0)
    {
      NSUInteger words = 0;
      for (NSUInteger i = selection.location; i < NSMaxRange(selection); i++)
        words += items[i].isPause || items[i].isRemoved ? 0 : 1;
      foot = words == 0 && items[selection.location].isRemoved
          ? TL(@"A removed word is selected")
        : words == 0 ? TL(@"A pause is selected")
        : words == 1 ? TL(@"1 word selected")
        : [NSString stringWithFormat: TL(@"%lu words selected"),
            (unsigned long)words];
    }
  else if ([items count] > 0)
    foot = [NSString stringWithFormat: TL(@"%lu words"),
             (unsigned long)[[_text.transcript words] count]];
  [_foot setStringValue: foot];
  [_hint setStringValue: [items count] > 0 && selection.length == 0
    ? TL(@"Select words and press Delete to cut them.") : @""];
}

#pragma mark - What is said above the text

- (VESpeechModel *)modelWithID:(NSString *)modelID
{
  for (VESpeechModel *model in [[VESpeechQueue sharedQueue].service models])
    if ([model.identifier isEqualToString: modelID])
      return model;
  return nil;
}

- (VETranscriptNotice *)noticeAboutModel
{
  VESpeechModelFetcher *fetcher = [VESpeechModelFetcher sharedFetcher];
  if (fetcher.modelID != nil)
    {
      VETranscriptNotice *notice = [VETranscriptNotice noticeWithText:
        TL(@"Downloading the speech model. The recognition starts by itself "
           @"afterwards.")];
      notice->progress = fetcher.progress;
      notice->button = [TL(@"Cancel") copy];
      notice->action = @selector(cancelDownload:);
      return notice;
    }
  VESpeechModel *model =
    [self modelWithID: [[VESpeechQueue sharedQueue] modelIDToFetch]];
  NSString *size = [VESpeechModelFetcher textOfSize: model.size];
  NSString *text = [NSString stringWithFormat:
    TL(@"Recognizing speech needs a model, a file of %@ that is downloaded "
       @"once. After that everything happens on this computer; your "
       @"recordings are never sent anywhere."), size];
  if (fetcher.error != nil)
    text = [NSString stringWithFormat:
      TL(@"The download did not finish. %@"),
      [fetcher.error localizedDescription]];
  VETranscriptNotice *notice = [VETranscriptNotice noticeWithText: text];
  notice->button =
    [[NSString stringWithFormat: TL(@"Download (%@)"), size] retain];
  notice->toolTip = [TL(@"Downloads the model from the internet and then "
                        @"recognizes the speech. Preferences offer smaller "
                        @"and larger ones.") copy];
  notice->action = @selector(downloadModel:);
  return notice;
}

- (VETranscriptNotice *)noticeAboutWorkOn:(NSArray<VEMediaAsset *> *)assets
{
  VESpeechQueue *queue = [VESpeechQueue sharedQueue];
  /* All of them wait for the same. */
  VESpeechState state =
    [queue stateOfFile: [[assets firstObject].fileURL path]];
  if (state == VESpeechStateNoService)
    return [VETranscriptNotice noticeWithText:
      TL(@"Speech cannot be recognized on this computer.")];
  if (state == VESpeechStateNoModel)
    return [self noticeAboutModel];
  double done = 0.0, all = 0.0;
  BOOL paused = NO;
  for (VEMediaAsset *asset in assets)
    {
      NSString *path = [asset.fileURL path];
      done += [queue progressOfFile: path] * asset.durationSeconds;
      all += asset.durationSeconds;
      if ([queue stateOfFile: path] == VESpeechStatePaused)
        paused = YES;
    }
  VETranscriptNotice *notice = [VETranscriptNotice noticeWithText: paused
    ? TL(@"The recognition waits until the computer has time for it.")
    : TL(@"Recognizing speech on this computer. You can go on working.")];
  notice->progress = all > 0.0 ? done / all : 0.0;
  notice->button = [TL(@"Cancel") copy];
  notice->toolTip = [TL(@"Stops the recognition. The words that are there "
                        @"stay.") copy];
  notice->action = @selector(cancelRecognition:);
  return notice;
}

- (VETranscriptNotice *)notice
{
  VEFilmSpeech *speech = _document.speech;
  NSArray<VEMediaAsset *> *atWork = [speech assetsAtWork];
  if ([atWork count] > 0)
    return [self noticeAboutWorkOn: atWork];
  if ([[speech failedAssets] count] > 0)
    {
      NSString *path = [[[speech failedAssets] firstObject].fileURL path];
      VETranscriptNotice *notice = [VETranscriptNotice noticeWithText:
        [NSString stringWithFormat: TL(@"The speech in \"%@\" could not be "
                                       @"recognized. %@"),
          [path lastPathComponent],
          [[[VESpeechQueue sharedQueue] errorOfFile: path]
            localizedDescription]]];
      notice->button = [TL(@"Try Again") copy];
      notice->action = @selector(tryAgain:);
      return notice;
    }
  NSUInteger open = [[speech assetsToRecognize] count];
  if (open > 0)
    {
      /* Whoever has a transcript knows what this is about. */
      VETranscriptNotice *notice = [VETranscriptNotice noticeWithText:
        [[_text.transcript words] count] > 0
          ? TL(@"There is sound in the film whose words are not known yet.")
          : TL(@"The transcript shows the words that are spoken in the film: "
               @"to find a place, to make subtitles, and to cut the film "
               @"like a text. They are recognized on this computer, in the "
               @"background; nothing is sent anywhere.")];
      notice->button = [TL(@"Recognize Speech") copy];
      notice->toolTip = [TL(@"Writes down what is said in the film. This "
        @"takes a while; you can go on working.") copy];
      notice->action = @selector(recognizeFilm:);
      return notice;
    }
  if ([_text.transcript.items count] > 0)
    return nil;
  return [VETranscriptNotice noticeWithText:
    [[_document.project clipsHeard] count] == 0
      ? TL(@"The transcript shows the words that are spoken in the film. "
           @"There is no sound in the film yet.")
      : TL(@"Nobody speaks in this film, or nothing was understood.")];
}

- (void)showNotice
{
  VETranscriptNotice *notice = [self notice];
  [_notice setHidden: notice == nil];
  [_notice setStringValue: notice != nil ? notice->text : @""];
  [_progress setHidden: notice == nil || notice->progress < 0.0];
  if (notice != nil && notice->progress >= 0.0)
    [_progress setDoubleValue: notice->progress];
  BOOL hasButton = notice != nil && notice->button != nil;
  [_noticeButton setHidden: !hasButton];
  if (hasButton && ![[_noticeButton title] isEqualToString: notice->button])
    {
      [_noticeButton setTitle: notice->button];
      NSRect frame = [_noticeButton frame];
      frame.size.width = ceil([notice->button sizeWithAttributes:
        @{ NSFontAttributeName: [_noticeButton font] }].width) + 30.0;
      [_noticeButton setFrame: frame];
    }
  if (hasButton)
    {
      [_noticeButton setAction: notice->action];
      [_noticeButton setToolTip: notice->toolTip];
    }
  [self layOutPane: _pane];
  [_pane setNeedsDisplay: YES];
}

- (void)downloadModel:(id)sender
{
  (void)sender;
  [[VESpeechModelFetcher sharedFetcher]
    fetchModelID: [[VESpeechQueue sharedQueue] modelIDToFetch]];
}

- (void)cancelDownload:(id)sender
{
  (void)sender;
  [[VESpeechModelFetcher sharedFetcher] cancel];
}

- (void)cancelRecognition:(id)sender
{
  (void)sender;
  [_document.speech cancel];
}

- (void)tryAgain:(id)sender
{
  (void)sender;
  [_document.speech recognizeAssets: [_document.speech failedAssets]];
}

- (void)recognizeFilm:(id)sender
{
  (void)sender;
  [_document.speech recognizeAssets: [_document.speech assetsToRecognize]];
}

#pragma mark - Recognizing on request

- (NSArray<VEMediaAsset *> *)assetsToRecognizeNow
{
  NSMutableArray<VEMediaAsset *> *assets = [NSMutableArray array];
  for (VEClip *clip in
         [_document.mainWindowController.timelineView selectedClips])
    {
      VEMediaAsset *asset = [_document.project assetWithID: clip.assetID];
      if (asset != nil && ![assets containsObject: asset])
        [assets addObject: asset];
    }
  if ([assets count] == 0 && !_shown)
    [assets addObjectsFromArray:
      [_document.mainWindowController.mediaBrowser selectedAssets]];
  VESpeechQueue *queue = [VESpeechQueue sharedQueue];
  NSMutableArray<VEMediaAsset *> *open = [NSMutableArray array];
  for (VEMediaAsset *asset in assets)
    {
      VESpeechState state = [queue stateOfFile: [asset.fileURL path]];
      if (asset.hasAudio
          && (state == VESpeechStateNone || state == VESpeechStateFailed))
        [open addObject: asset];
    }
  return [open count] > 0 ? open : [_document.speech assetsToRecognize];
}

- (NSArray<VEMediaAsset *> *)assetsToRecognizeAgain
{
  NSMutableArray<VEMediaAsset *> *assets = [NSMutableArray array];
  NSMutableArray<VEClip *> *clips = [NSMutableArray arrayWithArray:
    [_document.mainWindowController.timelineView selectedClips]];
  if ([clips count] == 0)
    [clips addObjectsFromArray: [_document.project clipsHeard]];
  for (VEClip *clip in clips)
    {
      VEMediaAsset *asset = [_document.project assetWithID: clip.assetID];
      if (asset.hasAudio && ![assets containsObject: asset]
          && [[VESpeechQueue sharedQueue] stateOfFile: [asset.fileURL path]]
               == VESpeechStateComplete)
        [assets addObject: asset];
    }
  return assets;
}

- (void)recognizeSpeech
{
  [_document.speech recognizeAssets: [self assetsToRecognizeNow]];
  [self showTranscript];
}

#pragma mark - Searching

- (void)searchChanged:(id)sender
{
  (void)sender;
  [self searchFor: [_search stringValue]];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
  if ([notification object] == _search)
    [self searchFor: [_search stringValue]];
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)editor
  doCommandBySelector:(SEL)command
{
  (void)editor;
  if (control != _search || !sel_isEqual(command, @selector(insertNewline:)))
    return NO;
  [self goToMatch: 1];
  return YES;
}

- (void)searchFor:(NSString *)text
{
  if (![[_search stringValue] isEqualToString: text])
    [_search setStringValue: text];
  [self markMatches];
  /* The one at the playhead or after it, or from the beginning. */
  double now = [_document.timelineController playheadTime];
  _match = [_matches count] > 0 ? 0 : NSNotFound;
  for (NSUInteger i = 0; i < [_matches count]; i++)
    if (_text.transcript.items[[_matches[i] rangeValue].location].end > now)
      {
        _match = i;
        break;
      }
  [self showMatch];
}

- (void)markMatches
{
  NSString *text = [_search stringValue];
  ASSIGN(_matches, [text length] > 0
    ? [_text.transcript rangesOfText: text] : nil);
  if (_match == NSNotFound || _match >= [_matches count])
    _match = [_matches count] > 0 ? 0 : NSNotFound;
  [_text setMatches: _matches current: _match];
  [_previous setEnabled: [_matches count] > 1];
  [_next setEnabled: [_matches count] > 1];
}

- (void)showMatch
{
  [_text setMatches: _matches current: _match];
  if (_match != NSNotFound)
    [_text revealItem: [_matches[_match] rangeValue].location];
  [self showFoot];
}

- (void)goToMatch:(NSInteger)step
{
  NSInteger count = (NSInteger)[_matches count];
  if (count == 0)
    return;
  _match = (NSUInteger)(((NSInteger)_match + step + count) % count);
  [self showMatch];
  [self goToItem:
    _text.transcript.items[[_matches[_match] rangeValue].location]];
}

- (void)previousMatch:(id)sender
{
  (void)sender;
  [self goToMatch: -1];
}

- (void)nextMatch:(id)sender
{
  (void)sender;
  [self goToMatch: 1];
}

#pragma mark - VETranscriptViewDelegate

- (void)goToItem:(VETranscriptItem *)item
{
  /* The first picture in which the word is heard. */
  double fps = _document.project.settings.fps;
  double time = ceil(item.start * fps - 1e-6) / fps;
  TimelineController *timeline = _document.timelineController;
  [timeline setPlayheadTime: MIN(time, MAX(item.start, item.end - 1.0 / fps))];
  VETimelineView *view = [timeline timelineView];
  [view revealPlayhead];
  [_document.viewerController showTimelineAtTime: [timeline playheadTime]];
}

- (void)transcriptView:(id)view didGoToItem:(VETranscriptItem *)item
{
  (void)view;
  [self goToItem: item];
}

- (void)transcriptViewDidChangeSelection:(id)view
{
  (void)view;
  [self showFoot];
}

- (void)transcriptViewDidRequestTogglePlayback:(id)view
{
  (void)view;
  [_document.timelineController toggleTimelinePlayback: nil];
}

- (void)transcriptViewDidRequestDelete:(id)view
{
  (void)view;
  [self cutSelection];
}

/* Each word is a step of its own to undo. With an empty text the word leaves
 * the transcript: nobody said it. */
- (void)transcriptView:(id)view didCorrectItem:(VETranscriptItem *)item
                    to:(NSString *)text
{
  (void)view;
  /* As it was recognized: there is nothing to correct any more. */
  BOOL same = [text isEqualToString: item.recognizedText];
  if ((same && !item.isCorrected && !item.isRemoved)
      || ([text length] == 0 && item.isRemoved))
    return;
  NSDictionary *corrections = [_document.project
    correctionsWithText: same ? nil : text forItem: item];
  VESetProjectValueCommand *command = [[VESetProjectValueCommand alloc]
    initWithProject: _document.project
            keyPath: @"spokenCorrections"
              value: corrections
               name: TL(@"Correct Word")];
  [_document.commandStack endCoalescing];
  [_document.commandStack executeCommand: command];
  [command release];
}

- (NSMenu *)menuForTranscriptView:(id)view
{
  (void)view;
  NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
  [AppDelegate addWordItemsToMenu: menu];
  [menu addItem: [NSMenuItem separatorItem]];
  [AppDelegate addSpeechItemsToMenu: menu];
  return menu;
}

@end
