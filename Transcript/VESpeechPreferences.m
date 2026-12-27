/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeechPreferences.h"

#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"
#import "VEErrorPanel.h"
#import "VEHelpPanel.h"
#import "VEPreferences+Speech.h"
#import "VESpeechModelFetcher.h"
#import "VESpeechQueue.h"
#import "VESpeechRecognizer.h"
#import "VETranscriptTexts.h"
#import "VEUtilityPanel.h"

static const CGFloat kPanelWidth = 440.0;
static const CGFloat kPopupWidth = 270.0;

@implementation VESpeechPreferences
{
  NSButton *_checkbox;
  NSArray<NSString *> *_modelIDs;   // in the popup after the first item
}

@synthesize window = _window;
@synthesize modelPopup = _modelPopup;
@synthesize languagePopup = _languagePopup;
@synthesize modelButton = _modelButton;
@synthesize stateLabel = _stateLabel;

+ (instancetype)sharedPreferences
{
  static VESpeechPreferences *shared = nil;
  if (shared == nil)
    shared = [self new];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      [VEPreferences resetSpeechAsWell];
      self.confirms = ^BOOL(NSString *text) {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert setMessageText: TL(@"Remove the speech model?")];
        [alert setInformativeText: text];
        [alert addButtonWithTitle: TL(@"Remove")];
        [alert addButtonWithTitle: TL(@"Cancel")];
        return [alert runModal] == NSAlertFirstButtonReturn;
      };
      [[NSNotificationCenter defaultCenter]
        addObserver: self selector: @selector(modelDidChange:)
               name: VESpeechModelFetcherDidChangeNotification object: nil];
    }
  return self;
}

#pragma mark - In the Preferences window

- (void)addRowsToLayout:(VEDialogLayout *)layout
{
  NSButton *button =
    [VEDialogLayout pushButtonWithTitle: TL(@"Speech Recognition...")
                                 target: self action: @selector(showPanel:)];
  [button setToolTip:
    TL(@"Whether the speech in recordings is recognized by itself, with "
       @"which model and in which language")];
  [layout addRowWithLabel: TL(@"Speech:") controls: @[ button ]];
}

- (void)load
{
  if (_window != nil)
    [self loadPanel];
}

- (void)apply:(id)sender
{
  (void)sender;
  [VEPreferences sharedPreferences].recognizesRecordings =
    [_checkbox state] == NSOnState;
}

#pragma mark - The panel

- (id<VESpeechService>)service
{
  return [VESpeechQueue sharedQueue].service;
}

- (void)build
{
  _window = [[VEUtilityPanel alloc]
    initWithContentRect: NSMakeRect(0, 0, kPanelWidth, 200)
              styleMask: NSTitledWindowMask | NSClosableWindowMask
                backing: NSBackingStoreBuffered defer: YES];
  [_window setTitle: TL(@"Speech Recognition")];
  [_window setReleasedWhenClosed: NO];
  [_window setHidesOnDeactivate: NO];
  VEDialogLayout *layout = [[[VEDialogLayout alloc]
    initWithView: [_window contentView] left: METRICS_CONTENT_SIDE_MARGIN
      labelWidth: [VEDialogLayout widthOfLabels:
                    @[ TL(@"Model:"), TL(@"Language:") ]]] autorelease];

  _modelPopup = [VEDialogLayout popUpButtonWithItems: @[] width: kPopupWidth];
  [_modelPopup setTarget: self];
  [_modelPopup setAction: @selector(choose:)];
  [_modelPopup setToolTip:
    TL(@"Model: the file that knows how words sound. Larger ones make fewer "
       @"mistakes and take longer.")];
  [layout addRowWithLabel: TL(@"Model:") controls: @[ _modelPopup ]];
  _stateLabel = [VEDialogLayout valueLabelWithString: @"" width: 300];
  [layout addRowWithLabel: @"" controls: @[ _stateLabel ]];
  _modelButton = [VEDialogLayout pushButtonWithTitle: TL(@"Remove")
    target: self action: @selector(changeModel:)];
  [layout addRowWithLabel: @"" controls: @[ _modelButton ]];

  [layout beginGroup];
  _languagePopup =
    [VEDialogLayout popUpButtonWithItems: @[] width: kPopupWidth];
  [_languagePopup setTarget: self];
  [_languagePopup setAction: @selector(choose:)];
  [_languagePopup setToolTip:
    TL(@"The language that is spoken. Automatic finds it out from the "
       @"sound; choose it when that goes wrong, for example with short "
       @"recordings.")];
  [layout addRowWithLabel: TL(@"Language:") controls: @[ _languagePopup ]];

  [layout beginGroup];
  _checkbox =
    [VEDialogLayout checkboxWithTitle: TL(@"Recognize Speech in Recordings")
                               target: self action: @selector(apply:)];
  [_checkbox setToolTip:
    TL(@"Writes down what was said in a recording as soon as it has ended, "
       @"in the background and on this computer. Without it choose Timeline "
       @"> Speech > Recognize Speech when you need it.")];
  [layout addToggleRowWithLabel: @"" controls: @[ _checkbox ]];

  [layout beginGroup];
  NSTextField *note = [VEDialogLayout labelWithString:
    TL(@"Everything happens on this computer. Neither sound nor text is "
       @"sent anywhere; only a model is downloaded, when you ask for it. "
       @"Words that were recognized are kept, so nothing is done twice.")];
  CGFloat width = kPanelWidth - 2.0 * METRICS_CONTENT_SIDE_MARGIN;
  [[note cell] setWraps: YES];
  [note setFrameSize: NSMakeSize(width, [VEDialogLayout
    heightOfText: [note stringValue] font: [note font] width: width - 4.0]
      + 4.0)];
  [layout addFullWidthView: note];

  NSButton *close = [VEDialogLayout pushButtonWithTitle: TL(@"Close")
    target: _window action: @selector(performClose:)];
  [close setKeyEquivalent: @"\r"];
  [layout finishInWindow: _window buttons: @[ close ]];
  [_window center];
}

- (void)showPanel:(id)sender
{
  (void)sender;
  if (_window == nil)
    [self build];
  [self loadPanel];
  [_window makeKeyAndOrderFront: nil];
}

/* The name of a language in the language of the interface. */
- (NSString *)nameOfLanguage:(NSString *)code
{
  NSString *interface = [[[NSBundle mainBundle] preferredLocalizations]
                          firstObject];
  NSLocale *locale = [[[NSLocale alloc] initWithLocaleIdentifier:
    [interface isEqualToString: @"German"] ? @"de" : @"en"] autorelease];
  NSString *name = [locale displayNameForKey: NSLocaleLanguageCode
                                       value: code];
  return [name length] > 0 ? [name capitalizedString] : code;
}

- (void)loadLanguages
{
  NSString *chosen = [VEPreferences sharedPreferences].speechLanguage;
  NSMutableArray<NSArray<NSString *> *> *languages = [NSMutableArray array];
  for (NSString *code in [[self service] languages])
    [languages addObject: @[ [self nameOfLanguage: code], code ]];
  [languages sortUsingComparator: ^NSComparisonResult(NSArray *a, NSArray *b) {
    return [a[0] localizedCaseInsensitiveCompare: b[0]];
  }];
  [_languagePopup removeAllItems];
  [_languagePopup addItemWithTitle: TL(@"Automatic")];
  for (NSArray<NSString *> *language in languages)
    {
      [_languagePopup addItemWithTitle: language[0]];
      [[_languagePopup lastItem] setRepresentedObject: language[1]];
      if ([language[1] isEqualToString: chosen])
        [_languagePopup selectItem: [_languagePopup lastItem]];
    }
}

- (VESpeechModel *)modelWithID:(NSString *)modelID
{
  for (VESpeechModel *model in [[self service] models])
    if ([model.identifier isEqualToString: modelID])
      return model;
  return nil;
}

- (NSString *)choiceInWords
{
  VESpeechQueue *queue = [VESpeechQueue sharedQueue];
  VESpeechModel *model =
    [self modelWithID: [queue modelID] ?: [queue modelIDToFetch]];
  NSString *language = [VEPreferences sharedPreferences].speechLanguage;
  return [NSString stringWithFormat: TL(@"Model: %@. Language: %@."),
    model.name, [language length] > 0 ? [self nameOfLanguage: language]
                                      : TL(@"Automatic")];
}

/* The four that suffice, with the word for what one gets. The others keep
 * the names they have where they come from. */
+ (NSArray<NSArray<NSString *> *> *)plainModels
{
  return @[ @[ @"tiny-q8_0", TL(@"Fast") ],
            @[ @"base-q8_0", TL(@"Balanced") ],
            @[ @"small-q8_0", TL(@"Accurate") ],
            @[ @"large-v3-turbo-q8_0", TL(@"Most Accurate") ] ];
}

- (NSString *)titleOfModel:(VESpeechModel *)model
{
  NSString *size = [VESpeechModelFetcher textOfSize: model.size];
  NSString *name = model.name;
  for (NSArray<NSString *> *plain in [VESpeechPreferences plainModels])
    {
      if ([plain[0] isEqualToString: model.identifier])
        {
          name = plain[1];
        }
    }
  return [NSString stringWithFormat: model.isInstalled
            ? TL(@"%@ (%@, installed)") : @"%@ (%@)", name, size];
}

- (void)addModel:(VESpeechModel *)model
{
  VEPreferences *preferences = [VEPreferences sharedPreferences];
  [_modelPopup addItemWithTitle: [self titleOfModel: model]];
  [[_modelPopup lastItem] setRepresentedObject: model.identifier];
  if ([model.identifier isEqualToString: preferences.speechModelID])
    {
      [_modelPopup selectItem: [_modelPopup lastItem]];
    }
}

- (void)loadModels
{
  VEPreferences *preferences = [VEPreferences sharedPreferences];
  VESpeechModel *best =
    [self modelWithID: [[self service] recommendedModelID]];
  [_modelPopup removeAllItems];
  [_modelPopup addItemWithTitle: best == nil ? TL(@"Automatic")
    : [NSString stringWithFormat: TL(@"Automatic: %@"),
                [self titleOfModel: best]]];
  NSMutableArray<VESpeechModel *> *others =
    [NSMutableArray arrayWithArray: [[self service] models]];
  for (NSArray<NSString *> *plain in [VESpeechPreferences plainModels])
    {
      VESpeechModel *model = [self modelWithID: plain[0]];
      if (model != nil)
        {
          [self addModel: model];
          [others removeObject: model];
        }
    }
  if ([others count] > 0 && [others count] < [[[self service] models] count])
    {
      [[_modelPopup menu] addItem: [NSMenuItem separatorItem]];
    }
  for (VESpeechModel *model in others)
    {
      /* They write down nonsense in any other language. */
      if (!model.isEnglishOnly
          || [preferences.speechLanguage isEqualToString: @"en"])
        {
          [self addModel: model];
        }
    }
}

/* The one that the popup shows. */
- (VESpeechModel *)chosenModel
{
  return [self modelWithID: [[_modelPopup selectedItem] representedObject]
    ?: [[self service] recommendedModelID]];
}

- (void)showState
{
  VESpeechModel *model = [self chosenModel];
  VESpeechModelFetcher *fetcher = [VESpeechModelFetcher sharedFetcher];
  NSString *size = [VESpeechModelFetcher textOfSize: model.size];
  NSString *state = nil, *title = TL(@"Remove"), *tip = nil;
  BOOL enabled = YES;
  if (![[self service] isAvailable] || model == nil)
    {
      state = TL(@"Speech recognition does not work on this computer.");
      enabled = NO;
    }
  else if (fetcher.modelID != nil)
    {
      state = [NSString stringWithFormat: TL(@"Downloading, %.0f %%"),
                        fetcher.progress * 100.0];
      title = TL(@"Cancel");
      tip = TL(@"Stops the download. What has arrived is used by the next "
               @"one.");
    }
  else if (model.isInstalled)
    {
      state = TL(@"This model is on this computer.");
      enabled = model.canBeRemoved;
      tip = enabled ? TL(@"Deletes the file of the model. It can be "
                         @"downloaded again.")
        : TL(@"This model came with the system or another application, which "
             @"has to remove it.");
    }
  else
    {
      state = fetcher.error != nil ? [fetcher.error localizedDescription]
        : TL(@"This model is not on this computer yet.");
      title = [NSString stringWithFormat: TL(@"Download (%@)"), size];
      tip = TL(@"Downloads the model from the internet. This is the only "
               @"thing that recognizing speech needs the internet for.");
    }
  [_stateLabel setStringValue: state];
  [_modelButton setTitle: title];
  [_modelButton setToolTip: tip];
  [_modelButton setEnabled: enabled];
  NSRect frame = [_modelButton frame];
  [_modelButton sizeToFit];
  frame.size.width = MAX(NSWidth([_modelButton frame]), 90.0);
  [_modelButton setFrame: frame];
}

- (void)loadPanel
{
  [_checkbox setState: [VEPreferences sharedPreferences].recognizesRecordings
                         ? NSOnState : NSOffState];
  [self loadLanguages];
  [self loadModels];
  [self showState];
}

- (void)modelDidChange:(NSNotification *)notification
{
  (void)notification;
  if (_window == nil)
    return;
  /* Not at every step of a download: the popup may be open. */
  if ([VESpeechModelFetcher sharedFetcher].modelID == nil)
    [self loadModels];
  [self showState];
}

- (void)choose:(id)sender
{
  VEPreferences *preferences = [VEPreferences sharedPreferences];
  if (sender == _languagePopup)
    preferences.speechLanguage =
      [[_languagePopup selectedItem] representedObject];
  else
    preferences.speechModelID = [[_modelPopup selectedItem] representedObject];
  [self loadModels];
  [self showState];
  [[VESpeechQueue sharedQueue] lookAgain];
}

- (void)changeModel:(id)sender
{
  (void)sender;
  VESpeechModel *model = [self chosenModel];
  VESpeechModelFetcher *fetcher = [VESpeechModelFetcher sharedFetcher];
  if (fetcher.modelID != nil)
    {
      [fetcher cancel];
      return;
    }
  if (!model.isInstalled)
    {
      [fetcher fetchModelID: model.identifier];
      return;
    }
  if (!self.confirms(model.isShared
        ? TL(@"The Whisper application on this computer uses the same file. "
             @"It will not have this model any more either.")
        : TL(@"What was recognized already is kept. The model can be "
             @"downloaded again.")))
    return;
  NSError *error = nil;
  if (![[self service] removeModelWithID: model.identifier error: &error])
    [VEErrorPanel presentError: error];
  [self loadPanel];
  [[VESpeechQueue sharedQueue] lookAgain];
}

#pragma mark - In the guide

+ (VEHelpTopic *)helpTopic
{
  NSString *menu = TL(@"Speech"), *timeline = _(@"Timeline");
  NSArray *steps = @[
    @[ TL(@"The transcript shows the words that are spoken in the film. It "
          @"comes by itself some time after a recording has ended; for other "
          @"films choose %@. The first time a model has to be downloaded. "
          @"Everything else happens on this computer."),
       @[ @[ timeline, menu, TL(@"Recognize Speech") ] ] ],
    @[ TL(@"To see it choose %@. Click a word to go there. The field above "
          @"searches it. Double click a word that is wrong to correct it; "
          @"gray words are those that were not heard clearly."),
       @[ @[ _(@"View"), TL(@"Transcript") ] ] ],
    @[ TL(@"Many wrong words mostly come from the wrong language or from a "
          @"small model. Choose %@: it asks which ones to use and keeps your "
          @"corrections."),
       @[ @[ timeline, menu, TL(@"Recognize Again...") ] ] ],
    @[ TL(@"To cut something out select its words and press Delete, or choose "
          @"%@: the picture and all sounds at that time go with them. A "
          @"number in brackets is a pause, which can be selected and deleted "
          @"like a word. %@ takes the middle out of many pauses at once and "
          @"says how much shorter the film gets."),
       @[ @[ timeline, menu, TL(@"Ripple Delete Words") ],
          @[ timeline, menu, TL(@"Shorten Pauses...") ] ] ],
    @[ TL(@"When a sentence was said several times, all attempts have an "
          @"orange mark. Click the good one and choose %@. Listen to the "
          @"cuts afterwards: every change can be undone."),
       @[ @[ timeline, menu, TL(@"Keep Only This Take") ] ] ],
    @[ TL(@"%@ writes what is said under the picture, and %@ suggests names "
          @"and places for chapters."),
       @[ @[ timeline, menu, TL(@"Subtitles from Speech") ],
          @[ timeline, menu, TL(@"Chapters from Pauses...") ] ] ],
    @[ TL(@"Speech recognition makes mistakes, above all with names and "
          @"noise, and mostly leaves out sounds like \"um\", which can "
          @"therefore not be found here."),
       @[] ]
  ];
  NSMutableArray *texts = [NSMutableArray array];
  NSMutableArray *paths = [NSMutableArray array];
  for (NSArray *step in steps)
    {
      [texts addObject: step[0]];
      [paths addObjectsFromArray: step[1]];
    }
  return [[[VEHelpTopic alloc]
    initWithQuestion: TL(@"Cut a film by the words that are spoken in it")
                text: [texts componentsJoinedByString: @"\n\n"]
           menuPaths: paths] autorelease];
}

+ (NSArray<NSArray<NSString *> *> *)terms
{
  return @[
    @[ TL(@"Retake"),
       TL(@"Another attempt at a sentence or a shot, because the one before "
          @"went wrong. The best one stays in the film.") ],
    @[ TL(@"Transcript"),
       TL(@"The words that are spoken in a film, as a text. Cutting the text "
          @"cuts the film.") ] ];
}

+ (NSString *)whatAssistantsRead
{
  return TL(@"It also reads the words that are spoken in the film, once they "
            @"were recognized.");
}

@end
