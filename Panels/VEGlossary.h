/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The words of the trade, each with a sentence or two on what it does and
 * when to use it. Buttons show the sentences as tooltips and Help >
 * Glossary shows them all, so both always say the same. Menu items have
 * no tooltips because the toolkit does not show any in menus. */
@interface VEGlossary : NSObject

/* @[ term, explanation ], translated and in alphabetical order. */
+ (NSArray<NSArray<NSString *> *> *)entries;

/* The explanation of a translated term, nil when it is not in the
 * glossary. */
+ (NSString *)explanationOfTerm:(NSString *)term;

@end
