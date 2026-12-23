/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeechRecognizer.h"

/* SpeechRecognition.framework of the system, loaded when it is first needed:
 * VideoEdit works without it. */
@interface VESpeechFramework : NSObject <VESpeechService>
@end
