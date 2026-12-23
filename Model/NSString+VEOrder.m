/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NSString+VEOrder.h"

@implementation NSString (VEOrder)

- (NSComparisonResult)ve_compareAsName:(NSString *)other
{
  return [self compare: other
               options: (NSCaseInsensitiveSearch | NSNumericSearch
                         | NSWidthInsensitiveSearch | NSForcedOrderingSearch)
                 range: NSMakeRange(0, [self length])
                locale: [NSLocale currentLocale]];
}

@end
