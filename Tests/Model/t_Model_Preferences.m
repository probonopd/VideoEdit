/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the editor should do before a project says otherwise: the format
 * a new film gets, whether proxies are made, and how soon unsaved work
 * is written to the recovery record. Kept in the defaults, with sane
 * values when nothing was ever chosen. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEPreferences.h"
#import "VEProjectSettings.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VEPreferences *preferences = [VEPreferences sharedPreferences];
  [preferences resetToDefaults];

  PASS(preferences.defaultWidth == 1920 && preferences.defaultHeight == 1080,
       "a new film is Full HD unless something else was chosen (%dx%d)",
       preferences.defaultWidth, preferences.defaultHeight);
  PASS(preferences.defaultFPS == 30.0, "at 30 frames per second (%g)",
       preferences.defaultFPS);
  PASS(preferences.proxyMode == VEProxyModeAutomatic,
       "proxies are made when they are needed");
  PASS(preferences.recoveryDelay == 2.0,
       "and unsaved work is written two seconds after an edit (%g)",
       preferences.recoveryDelay);

  /* What is chosen is remembered. */
  preferences.defaultWidth = 1280;
  preferences.defaultHeight = 720;
  preferences.defaultFPS = 25.0;
  preferences.proxyMode = VEProxyModeNever;
  preferences.recoveryDelay = 10.0;

  [[NSUserDefaults standardUserDefaults] synchronize];
  PASS([VEPreferences sharedPreferences].defaultWidth == 1280
       && [VEPreferences sharedPreferences].defaultFPS == 25.0
       && [VEPreferences sharedPreferences].proxyMode == VEProxyModeNever
       && [VEPreferences sharedPreferences].recoveryDelay == 10.0,
       "what was chosen is what is read back");

  /* Nonsense is refused rather than kept. */
  preferences.defaultWidth = 0;
  preferences.defaultFPS = -5.0;
  preferences.recoveryDelay = 0.0;
  PASS(preferences.defaultWidth == 1280,
       "a frame size of nothing is not taken (%d)", preferences.defaultWidth);
  PASS(preferences.defaultFPS == 25.0,
       "and neither is a frame rate below zero (%g)", preferences.defaultFPS);
  PASS(preferences.recoveryDelay == 10.0,
       "nor a recovery that never happens (%g)", preferences.recoveryDelay);

  /* The settings a new project starts from follow the preferences. */
  VEProjectSettings *settings = [preferences settingsForNewProject];
  PASS(settings.width == 1280 && settings.height == 720
       && settings.fps == 25.0 && settings.proxyMode == VEProxyModeNever,
       "a new project starts from them (%dx%d @ %g)",
       settings.width, settings.height, settings.fps);

  [preferences resetToDefaults];
  PASS([VEPreferences sharedPreferences].defaultWidth == 1920,
       "and they can be put back to what they were");

  /* How the timeline looks can be made easier to read (SPEC 41). */
  PASS(preferences.timelineTextSize == 9.0 && !preferences.highContrast,
       "the timeline starts with small text in its usual colours");
  __block NSUInteger changes = 0;
  id observer = [[NSNotificationCenter defaultCenter]
    addObserverForName: VEPreferencesDidChangeNotification
                object: nil
                 queue: nil
            usingBlock: ^(NSNotification *note) { (void)note; changes++; }];
  preferences.timelineTextSize = 13.0;
  preferences.highContrast = YES;
  PASS(preferences.timelineTextSize == 13.0 && preferences.highContrast,
       "larger text and high contrast can be chosen");
  PASS(changes == 2, "and whoever draws is told (%lu)",
       (unsigned long)changes);
  preferences.timelineTextSize = 3.0;
  preferences.timelineTextSize = 60.0;
  PASS(preferences.timelineTextSize == 13.0,
       "text too small to read or too large to fit is refused (%g)",
       preferences.timelineTextSize);
  [[NSNotificationCenter defaultCenter] removeObserver: observer];
  [preferences resetToDefaults];
  PASS(preferences.timelineTextSize == 9.0 && !preferences.highContrast,
       "and they are put back with the rest");

  [arp release];
  return 0;
}
