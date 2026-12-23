/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEDialogLayout;
@class VEHelpTopic;

/* What the user can choose about recognizing speech: a button in
 * the Preferences window, which has no more room, and a panel of its own. */
@interface VESpeechPreferences : NSObject

+ (instancetype)sharedPreferences;

/* Adds the button to the Preferences window as it is built. */
- (void)addRowsToLayout:(VEDialogLayout *)layout;
/* Shows what is kept. */
- (void)load;

- (void)showPanel:(id)sender;
/* The model and the language that are used, for a question. */
- (NSString *)choiceInWords;
@property (nonatomic, readonly) NSWindow *window;
@property (nonatomic, readonly) NSPopUpButton *modelPopup;
@property (nonatomic, readonly) NSPopUpButton *languagePopup;
/* Downloads the model, cancels that, or removes it. */
@property (nonatomic, readonly) NSButton *modelButton;
@property (nonatomic, readonly) NSTextField *stateLabel;
/* Asks before a file goes that another application uses, too. */
@property (nonatomic, copy) BOOL (^confirms)(NSString *text);

/* The page of the guide. */
+ (VEHelpTopic *)helpTopic;
/* The words of the trade that come with it, for the glossary. */
+ (NSArray<NSArray<NSString *> *> *)terms;
/* What an assistant that is allowed to read the film gets of the speech. */
+ (NSString *)whatAssistantsRead;

@end
