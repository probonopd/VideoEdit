/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The texts of everything about speech are in a table of their own,
 * Transcript.strings, so that a build without it carries none of them. */
#define TL(key) \
  [[NSBundle mainBundle] localizedStringForKey: (key) value: @"" \
                                         table: @"Transcript"]
