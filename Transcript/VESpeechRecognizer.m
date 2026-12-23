/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeechRecognizer.h"

@implementation VESpeechModel

@synthesize identifier = _identifier;
@synthesize name = _name;
@synthesize size = _size;
@synthesize isInstalled = _installed;
@synthesize isEnglishOnly = _englishOnly;
@synthesize isShared = _isShared;
@synthesize canBeRemoved = _canBeRemoved;

+ (instancetype)modelWithIdentifier:(NSString *)identifier
                               name:(NSString *)name
                               size:(unsigned long long)size
                          installed:(BOOL)installed
                        englishOnly:(BOOL)englishOnly
{
  VESpeechModel *model = [[self new] autorelease];
  model->_identifier = [identifier copy];
  model->_name = [name copy];
  model->_size = size;
  model->_installed = installed;
  model->_englishOnly = englishOnly;
  return model;
}

- (void)dealloc
{
  [_identifier release];
  [_name release];
  [super dealloc];
}

@end
