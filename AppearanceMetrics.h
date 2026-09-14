/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef APPEARANCE_METRICS_H
#define APPEARANCE_METRICS_H

#import <AppKit/AppKit.h>

static const float METRICS_WIN_MIN_WIDTH = 500.0;

static const float METRICS_CONTENT_TOP_MARGIN = 15.0;
static const float METRICS_CONTENT_SIDE_MARGIN = 24.0;
static const float METRICS_CONTENT_BOTTOM_MARGIN = 20.0;

static const float METRICS_SPACE_8 = 8.0;
static const float METRICS_SPACE_12 = 12.0;
static const float METRICS_SPACE_16 = 16.0;
static const float METRICS_SPACE_20 = 20.0;
static const float METRICS_SPACE_24 = 24.0;

static const float METRICS_BUTTON_HEIGHT = 20.0;
static const float METRICS_BUTTON_MIN_WIDTH = 100.0;
static const float METRICS_BUTTON_HORIZ_INTERSPACE = 12.0;

static const float METRICS_TEXT_INPUT_FIELD_HEIGHT = 22.0;
static const float METRICS_RADIO_BUTTON_SIZE = 18.0;
static const float METRICS_RADIO_BUTTON_LINE_SPACING = 20.0;

#define METRICS_FONT_SYSTEM_REGULAR_13 ([NSFont systemFontOfSize: 13])
#define METRICS_FONT_SYSTEM_BOLD_13 ([NSFont boldSystemFontOfSize: 13])
#define METRICS_FONT_APPLICATION_13 ([NSFont systemFontOfSize: 13])
#define METRICS_FONT_SYSTEM_REGULAR_11 ([NSFont systemFontOfSize: 11])

#endif /* APPEARANCE_METRICS_H */
