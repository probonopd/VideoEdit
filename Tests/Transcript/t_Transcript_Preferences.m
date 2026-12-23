/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the user chooses about recognizing speech, and what is said about it
 * in the guide and to those who allow an assistant. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AppDelegate.h"
#import "VEGlossary.h"
#import "VEHelpPanel.h"
#import "VEPreferences+Speech.h"
#import "VEPreferencesPanel.h"
#import "VESpeechModelFetcher.h"
#import "VESpeechPreferences.h"
#import "VESpeechQueue.h"
#import "VETestFilm.h"
#import "VETestSpeech.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  VETestSpeechService *service = [[VETestSpeechService new] autorelease];
  service.installed = nil;
  [VESpeechQueue sharedQueue].service = service;
  VEPreferences *preferences = [VEPreferences sharedPreferences];
  preferences.speechModelID = nil;
  preferences.speechLanguage = nil;
  VESpeechPreferences *speech = [VESpeechPreferences sharedPreferences];

  [speech showPanel: nil];
  NSPopUpButton *models = speech.modelPopup;
  PASS([models numberOfItems] == 3 && [[models titleOfSelectedItem]
         isEqualToString: @"Automatic: Small (488 MB)"],
       "the model that suits the computer is what one gets");
  PASS([[speech.modelButton title] isEqualToString: @"Download (488 MB)"]
       && [service.downloads count] == 0, "and it is offered with its size");
  [VETestFilm run: 0.1];
  [VETestFilm shotNamed: @"speech-panel.png"];

  [models selectItemAtIndex: 1];
  [models sendAction: [models action] to: [models target]];
  PASS([preferences.speechModelID isEqualToString: @"tiny"]
       && [[speech.modelButton title] isEqualToString: @"Download (78 MB)"],
       "another one can be chosen");
  [speech.modelButton performClick: nil];
  PASS([[speech.modelButton title] isEqualToString: @"Cancel"],
       "the download can be stopped");
  PASS([VETestFilm wait: ^BOOL {
         return [[speech.modelButton title] isEqualToString: @"Remove"]
           && [speech.modelButton isEnabled]; }],
       "and a model that is there removed");
  PASS([[[VESpeechQueue sharedQueue] modelID] isEqualToString: @"tiny"],
       "it is the one that is used");

  /* --- another application uses it --- */
  service.shared = YES;
  __block NSString *asked = nil;
  speech.confirms = ^BOOL(NSString *text) {
    asked = [text retain];
    return NO;
  };
  [speech.modelButton performClick: nil];
  PASS([asked rangeOfString: @"Whisper"].length > 0
       && service.installed != nil,
       "a shared model says so before it goes, and stays when not wanted");
  speech.confirms = ^BOOL(NSString *text) { return YES; };
  [speech.modelButton performClick: nil];
  PASS(service.installed == nil
       && [[VESpeechQueue sharedQueue] modelID] == nil, "then it goes");

  /* --- languages --- */
  service.installed = @"tiny.en";
  PASS([[VESpeechQueue sharedQueue] modelID] == nil,
       "a model for English is not used for just any language");
  NSPopUpButton *languages = speech.languagePopup;
  NSInteger english = [languages indexOfItemWithRepresentedObject: @"en"];
  PASS([languages numberOfItems] == 4 && [[[languages itemAtIndex: english]
         title] isEqualToString: @"English"], "languages have names (%s)",
       [[[languages itemTitles] description] UTF8String]);
  [languages selectItemAtIndex: english];
  [languages sendAction: [languages action] to: [languages target]];
  PASS([preferences.speechLanguage isEqualToString: @"en"]
       && [models numberOfItems] == 4
       && [[[VESpeechQueue sharedQueue] modelID] isEqualToString: @"tiny.en"],
       "but it is when English is chosen");
  [preferences resetToDefaults];
  PASS(preferences.speechLanguage == nil && preferences.speechModelID == nil
       && preferences.recognizesRecordings, "all of it can be reset");

  /* --- the rest of the application knows --- */
  [[VEPreferencesPanel sharedPanel] show];
  [VETestFilm run: 0.1];
  NSWindow *window = [[VEPreferencesPanel sharedPanel] window];
  [VETestFilm shotNamed: @"preferences.png"];
  PASS(NSHeight([window frame]) < 780.0,
       "the preferences still fit on a screen (%.0f)",
       NSHeight([window frame]));
  NSUInteger pages = 0;
  for (VEHelpTopic *topic in [VEHelpPanel topics])
    if ([topic.question hasPrefix: @"Cut a film by the words"])
      pages++;
  PASS(pages == 1 && [VEGlossary explanationOfTerm: @"Transcript"] != nil,
       "the guide and the glossary explain it");
  [arp release];
  return 0;
}
