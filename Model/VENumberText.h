/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Numbers as the user reads and types them: with a decimal comma where the
 * language of the interface has one. What is typed may have a comma or a
 * point in every language. Files, helper programs and the film itself never
 * go through here, they always have the point. */
@interface VENumberText : NSObject

/* Of the language of the interface: the translation of ".". */
+ (NSString *)decimalSeparator;

/* Instead of that of the language, nil to go back to it; for tests. */
+ (void)setDecimalSeparator:(NSString *)separator;

/* Like the method of NSString, for a text that the user reads. */
+ (NSString *)stringWithFormat:(NSString *)format, ...
  NS_FORMAT_FUNCTION(1, 2);

/* The number a text begins with, whatever unit follows; nil without one. */
+ (NSNumber *)numberFromString:(NSString *)text;

/* The same, 0 without a number. */
+ (double)doubleFromString:(NSString *)text;

/* What a double click selects in a text that is one number, perhaps with a
 * unit: all of the number when the word that was clicked belongs to it. In
 * every other text the word itself. */
+ (NSRange)rangeOfNumberInString:(NSString *)text
                     clickedWord:(NSRange)word;

@end
