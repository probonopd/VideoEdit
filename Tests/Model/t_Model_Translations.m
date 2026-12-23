/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* VideoEdit speaks English and German. Every text the sources mark for
 * translation, and every name the model hands to the interface, must be
 * in both tables, with the same placeholders, or a German user sees
 * English in the middle of German or a message that crashes on its
 * format. The tables are UTF-8; umlauts have to survive reading them. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEEffectCatalog.h"
#import "VEAudioEffect.h"
#import "VETransitionModel.h"
#import "VEAutoMotionPreset.h"
#import "VEProjectTemplate.h"

static NSDictionary *table(NSString *language)
{
  NSString *path = [NSString stringWithFormat:
                     @"../../%@.lproj/Localizable.strings", language];
  NSString *text = [NSString stringWithContentsOfFile: path
                                             encoding: NSUTF8StringEncoding
                                                error: NULL];
  return [text propertyListFromStringsFileFormat];
}

/* The keys marked with _() in the application's sources. */
static NSSet *sourceKeys(void)
{
  NSMutableSet *keys = [NSMutableSet set];
  NSRegularExpression *call = [NSRegularExpression
    regularExpressionWithPattern:
      @"\\b_\\(\\s*(@\"(?:[^\"\\\\]|\\\\.)*\"(?:\\s*@?\"(?:[^\"\\\\]|\\\\.)*\")*)\\s*\\)"
                         options: 0
                           error: NULL];
  NSRegularExpression *piece = [NSRegularExpression
    regularExpressionWithPattern: @"\"((?:[^\"\\\\]|\\\\.)*)\""
                         options: 0
                           error: NULL];
  NSFileManager *fm = [NSFileManager defaultManager];
  for (NSString *dir in @[ @"Model", @"Commands", @"Engine", @"Workers",
                           @"Views", @"Controllers", @"Panels", @"Agent" ])
    {
      NSString *base = [@"../.." stringByAppendingPathComponent: dir];
      for (NSString *file in [fm contentsOfDirectoryAtPath: base error: NULL])
        {
          if (![[file pathExtension] isEqualToString: @"m"])
            continue;
          NSString *source = [NSString stringWithContentsOfFile:
                               [base stringByAppendingPathComponent: file]
                                                       encoding: NSUTF8StringEncoding
                                                          error: NULL];
          for (NSTextCheckingResult *m in
                 [call matchesInString: source options: 0
                                 range: NSMakeRange(0, [source length])])
            {
              NSString *literal = [source substringWithRange: [m rangeAtIndex: 1]];
              NSMutableString *key = [NSMutableString string];
              for (NSTextCheckingResult *p in
                     [piece matchesInString: literal options: 0
                                      range: NSMakeRange(0, [literal length])])
                [key appendString: [literal substringWithRange: [p rangeAtIndex: 1]]];
              [key replaceOccurrencesOfString: @"\\\"" withString: @"\""
                                      options: 0
                                        range: NSMakeRange(0, [key length])];
              [keys addObject: key];
            }
        }
    }
  return keys;
}

/* Labels in a text: the keys of every _(@"...") in it. */
static NSSet *labelsIn(NSString *text)
{
  NSMutableSet *labels = [NSMutableSet set];
  NSRegularExpression *call = [NSRegularExpression
    regularExpressionWithPattern: @"_\\(@\"([^\"]*)\"\\)"
                         options: 0
                           error: NULL];
  for (NSTextCheckingResult *m in
         [call matchesInString: text options: 0
                         range: NSMakeRange(0, [text length])])
    [labels addObject: [text substringWithRange: [m rangeAtIndex: 1]]];
  return labels;
}

/* A dialog sizes its label column with +[VEDialogLayout widthOfLabels:];
 * a row label left out of that list is cut off where its translation is
 * longer ("Waagerecht:" lost its colon). Returns "file: label" for each. */
static NSArray *unmeasuredRowLabels(void)
{
  NSMutableArray *result = [NSMutableArray array];
  NSRegularExpression *widths = [NSRegularExpression
    regularExpressionWithPattern: @"widthOfLabels:\\s*@\\[(.*?)\\]\\]"
                         options: NSRegularExpressionDotMatchesLineSeparators
                           error: NULL];
  NSRegularExpression *rows = [NSRegularExpression
    regularExpressionWithPattern:
      @"add(?:Toggle)?RowWithLabel:\\s*_\\(@\"([^\"]*)\"\\)"
                         options: 0
                           error: NULL];
  NSFileManager *fm = [NSFileManager defaultManager];
  for (NSString *dir in @[ @"Controllers", @"Panels" ])
    {
      NSString *base = [@"../.." stringByAppendingPathComponent: dir];
      for (NSString *file in [fm contentsOfDirectoryAtPath: base error: NULL])
        {
          if (![[file pathExtension] isEqualToString: @"m"])
            continue;
          NSString *source = [NSString stringWithContentsOfFile:
                               [base stringByAppendingPathComponent: file]
                                                       encoding: NSUTF8StringEncoding
                                                          error: NULL];
          NSMutableSet *measured = [NSMutableSet set];
          for (NSTextCheckingResult *m in
                 [widths matchesInString: source options: 0
                                   range: NSMakeRange(0, [source length])])
            [measured unionSet:
              labelsIn([source substringWithRange: [m rangeAtIndex: 1]])];
          if ([measured count] == 0)
            continue;
          for (NSTextCheckingResult *m in
                 [rows matchesInString: source options: 0
                                 range: NSMakeRange(0, [source length])])
            {
              NSString *label = [source substringWithRange: [m rangeAtIndex: 1]];
              if (![measured containsObject: label])
                [result addObject:
                  [NSString stringWithFormat: @"%@: %@", file, label]];
            }
        }
    }
  return result;
}

/* Names the model gives the interface, translated where they are shown. */
static NSSet *modelNames(void)
{
  NSMutableSet *names = [NSMutableSet set];
  for (VEEffectDefinition *definition in [VEEffectCatalog allEffects])
    {
      [names addObject: definition.label];
      [names addObject: definition.helpText];
      for (VEEffectParameterSpec *spec in definition.parameters)
        {
          [names addObject: spec.name];
          [names addObject: spec.helpText];
        }
    }
  for (VEAudioEffectType type = VEAudioEffectTypeEQ;
       type <= VEAudioEffectTypeNormalize; type++)
    {
      [names addObject: [VEAudioEffect humanLabelForType: type]];
      [names addObject: [VEAudioEffect helpTextForType: type]];
      for (NSString *name in [VEAudioEffect parameterNamesForType: type])
        {
          [names addObject: [VEAudioEffect labelForParameter: name
                                                      ofType: type]];
          [names addObject: [VEAudioEffect helpTextForParameter: name
                                                         ofType: type]];
        }
    }
  for (VEEffectPreset *preset in [VEEffectCatalog allPresets])
    [names addObject: preset.label];
  for (NSString *transition in [VETransitionModel offeredTransitionIDs])
    [names addObject: [VETransitionModel displayNameForTransitionID: transition]];
  for (VEAutoMotionPreset p = VEAutoMotionPresetNone;
       p <= VEAutoMotionPresetPanAndZoom; p++)
    [names addObject: VEAutoMotionPresetGetTitle(p)];
  NSString *templates = @"../../Resources/TitleTemplates";
  for (NSString *file in [[NSFileManager defaultManager]
                           contentsOfDirectoryAtPath: templates error: NULL])
    {
      NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:
        [templates stringByAppendingPathComponent: file]];
      if (plist[@"name"] != nil)
        [names addObject: plist[@"name"]];
    }
  /* All that the folder Voice can say, errors as well. */
  NSString *voice = [NSString
    stringWithContentsOfFile: @"../../Voice/VoiceEnhanceTexts.strings"
                    encoding: NSUTF8StringEncoding error: NULL];
  [names addObjectsFromArray:
    [[voice propertyListFromStringsFileFormat] allKeys]];
  for (VEProjectTemplate *project in [VEProjectTemplate builtInTemplates])
    {
      [names addObject: project.name];
      [names addObject: project.templateDescription];
    }
  return names;
}

static NSArray *placeholders(NSString *text)
{
  NSRegularExpression *spec = [NSRegularExpression
    regularExpressionWithPattern:
      @"%(?:\\d+\\$)?[-+ #0]*\\d*(?:\\.\\d+)?(?:l|ll|h)?[@dDuUxXoOfeEgGcCsSp%]"
                         options: 0
                           error: NULL];
  NSMutableArray *found = [NSMutableArray array];
  for (NSTextCheckingResult *m in
         [spec matchesInString: text options: 0
                         range: NSMakeRange(0, [text length])])
    [found addObject: [text substringWithRange: [m range]]];
  return found;
}

/* Words in Commands/ that are not marked with _(). A command has no other
 * words than its name, which stands in the Edit menu, and what it says when
 * it refuses something. */
static NSArray *unmarkedNames(void)
{
  NSMutableArray *found = [NSMutableArray array];
  NSRegularExpression *words = [NSRegularExpression
    regularExpressionWithPattern: @"(_\\(\\s*)?@\"[A-Z][a-z][^\"]*\""
                         options: 0
                           error: NULL];
  NSString *base = @"../../Commands";
  for (NSString *file in [[NSFileManager defaultManager]
         contentsOfDirectoryAtPath: base error: NULL])
    {
      if (![[file pathExtension] isEqualToString: @"m"])
        continue;
      NSString *source = [NSString stringWithContentsOfFile:
        [base stringByAppendingPathComponent: file]
        encoding: NSUTF8StringEncoding error: NULL];
      for (NSTextCheckingResult *m in
             [words matchesInString: source options: 0
                              range: NSMakeRange(0, [source length])])
        if ([m rangeAtIndex: 1].location == NSNotFound)
          [found addObject: [source substringWithRange: [m range]]];
    }
  return found;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  NSDictionary *english = table(@"English");
  NSDictionary *german = table(@"German");
  PASS([english count] > 400 && [german count] == [english count],
       "both tables are read (%lu and %lu entries)",
       (unsigned long)[english count], (unsigned long)[german count]);
  /* One text, two meanings ("Screen" the blend mode and the recording
   * source) would get one translation; each key must appear once. */
  for (NSString *language in @[ @"English", @"German" ])
    {
      NSString *text = [NSString stringWithContentsOfFile:
        [NSString stringWithFormat: @"../../%@.lproj/Localizable.strings",
                  language] encoding: NSUTF8StringEncoding error: NULL];
      NSUInteger entries = 0;
      for (NSString *line in [text componentsSeparatedByString: @"\n"])
        if ([line hasPrefix: @"\""])
          entries++;
      PASS(entries == [table(language) count],
           "every text is in the %s table once (%lu lines, %lu texts)",
           [language UTF8String], (unsigned long)entries,
           (unsigned long)[table(language) count]);
    }

  NSArray *unmeasured = unmeasuredRowLabels();
  PASS([unmeasured count] == 0,
       "every dialog row label is measured for the label column (not: %s)",
       [[unmeasured componentsJoinedByString: @", "] UTF8String]);

  NSArray *unmarked = unmarkedNames();
  PASS([unmarked count] == 0,
       "the name of every command is translated in the Edit menu (not: %s)",
       [[unmarked componentsJoinedByString: @", "] UTF8String]);

  NSMutableSet *needed = [NSMutableSet setWithSet: sourceKeys()];
  PASS([needed count] > 400, "the sources mark their texts (%lu)",
       (unsigned long)[needed count]);
  [needed unionSet: modelNames()];

  NSMutableArray *missing = [NSMutableArray array];
  NSMutableArray *badFormat = [NSMutableArray array];
  for (NSString *key in needed)
    {
      for (NSDictionary *language in @[ english, german ])
        {
          NSString *value = language[key];
          if (value == nil)
            [missing addObject: key];
          else if (![placeholders(key) isEqual: placeholders(value)])
            [badFormat addObject: key];
        }
    }
  PASS([missing count] == 0, "every text is in both tables (missing: %s)",
       [[missing componentsJoinedByString: @" | "] UTF8String]);
  PASS([badFormat count] == 0,
       "and every translation keeps the placeholders (%s)",
       [[badFormat componentsJoinedByString: @" | "] UTF8String]);

  PASS_EQUAL(german[@"File"], @"Ablage", "the menus are German");
  PASS_EQUAL(german[@"."], @",", "and numbers have a decimal comma");
  PASS_EQUAL(german[@"Brightness"], @"Helligkeit",
             "so are the names of effects");
  PASS([german[@"Zoom Out"] isEqualToString: @"Verkleinern"]
       && [german[@"Green"] isEqualToString: @"Grün"],
       "and umlauts arrive intact");
  PASS_EQUAL(english[@"gain-b"], @"Gain Blue",
             "English gives parameter names words");

  [arp release];
  return 0;
}
