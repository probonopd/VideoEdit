/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The measures of gershwin-eau-theme's AppearanceMetrics.h that an
 * application needs, with the same names and values; what only the theme
 * draws (title bars, scrollers, drawers) is left out. Take over changes from
 * there and do not put other numbers into the interface: spacing is always
 * one of the METRICS_SPACE values.
 *
 * The rules that go with them:
 * - The default button is in the lower right corner, Cancel to its left,
 *   then the others.
 * - Controls are 16 px apart, groups 20 px, a control and its label 8 px.
 * - No horizontal lines in dialogs and alerts: space tells groups apart.
 *
 * Exceptions, where a dialog's measures would cost the film its room: the
 * rows of the inspector and what is drawn in the timeline are set closer
 * and in the small and label fonts. */

#ifndef APPEARANCE_METRICS_H
#define APPEARANCE_METRICS_H

#import <AppKit/AppKit.h>

/* Alerts and simple dialogs. Not a minimum for windows with documents. */
static const float METRICS_ALERT_MIN_WIDTH = 500.0;

static const float METRICS_CONTENT_TOP_MARGIN = 15.0;
static const float METRICS_CONTENT_SIDE_MARGIN = 24.0;
static const float METRICS_CONTENT_BOTTOM_MARGIN = 20.0;

static const float METRICS_SPACE_8 = 8.0;
static const float METRICS_SPACE_12 = 12.0;
static const float METRICS_SPACE_16 = 16.0;
static const float METRICS_SPACE_20 = 20.0;
static const float METRICS_SPACE_24 = 24.0;

static const float METRICS_ICON_SIDE = 64.0;
static const float METRICS_TITLE_MESSAGE_GAP = 8.0;

static const float METRICS_BUTTON_HEIGHT = 20.0;
static const float METRICS_BUTTON_SMALL_HEIGHT = 17.0;
static const float METRICS_BUTTON_MIN_WIDTH = 100.0;
static const float METRICS_BUTTON_HORIZ_INTERSPACE = 12.0;
static const float METRICS_BUTTON_VERT_INTERSPACE = 12.0;
/* What a title keeps free on either side inside the button. */
static const float METRICS_BUTTON_TITLE_MIN_MARGIN = 16.0;

static const float METRICS_TEXT_INPUT_FIELD_HEIGHT = 22.0;
static const float METRICS_RADIO_BUTTON_SIZE = 18.0;
static const float METRICS_RADIO_BUTTON_LINE_SPACING = 20.0;
static const float METRICS_RADIO_BUTTON_SMALL_SIZE = 14.0;
static const float METRICS_RADIO_BUTTON_SMALL_LINE_SPACING = 18.0;

/* Message text, lists and tables; bold only for the titles of groups. */
#define METRICS_FONT_SYSTEM_REGULAR_13 ([NSFont systemFontOfSize: 13])
#define METRICS_FONT_SYSTEM_BOLD_13 ([NSFont boldSystemFontOfSize: 13])
#define METRICS_FONT_APPLICATION_13 ([NSFont systemFontOfSize: 13])
/* Informative text, headers of lists. */
#define METRICS_FONT_SYSTEM_REGULAR_11 ([NSFont systemFontOfSize: 11])
#define METRICS_FONT_SYSTEM_BOLD_11 ([NSFont boldSystemFontOfSize: 11])
/* Labels that belong to a slider or a button with an icon. */
#define METRICS_FONT_LABEL_10 ([NSFont systemFontOfSize: 10])

#endif /* APPEARANCE_METRICS_H */
