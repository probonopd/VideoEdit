/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEPreferences.h"

@interface VEPreferences (Speech)

/* Whether the speech of a recording is recognized as soon as it is in the
 * film; YES until the user turns it off. */
@property (nonatomic, assign) BOOL recognizesRecordings;
/* With which model; nil for the one that suits the computer. */
@property (nonatomic, copy) NSString *speechModelID;
/* In which language; nil to find it out from the sound. */
@property (nonatomic, copy) NSString *speechLanguage;

/* Has these reset together with all others; once is enough. */
+ (void)resetSpeechAsWell;

@end
