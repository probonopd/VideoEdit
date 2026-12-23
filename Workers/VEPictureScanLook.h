/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEPictureScanReader.h"

/* The arithmetic on small pictures, one or two at a time. */

enum { kVELookWidth = 64, kVELookHeight = 36 };

/* What is kept of a picture that is gone. */
typedef struct
{
  double time;
  /* How often each brightness and each value of both colors occurs. */
  unsigned int tones[96];
  unsigned char grid[kVELookWidth * kVELookHeight];
  /* Average brightness from 0 to 255 and that of the brightest tenth. */
  double mean, high;
  /* Parts of the picture: as dark as black, as bright as white, and of one
   * of the four most frequent shades, but not black, without any noise. */
  double black, white, flat;
  /* So many points to the right and down it moved as a whole since the one
   * before; only where that is measured. */
  double right, down;
} VEScanLook;

typedef struct
{
  int left, top, right, bottom;       /* the last two do not belong to it */
  int changed;                        /* so many of its points */
} VEScanBox;

extern void VEScanLookAt(const VEScanPicture *picture, VEScanLook *look);

/* 1 for the same tones, wherever they are in the picture: motion changes
 * little, another view much. */
extern double VEScanToneLikeness(const VEScanLook *a, const VEScanLook *b);
/* 1 for the same forms, 0 for none in common, whatever the brightness. */
extern double VEScanFormLikeness(const VEScanLook *a, const VEScanLook *b);
/* The average difference of the grids. */
extern double VEScanDifference(const VEScanLook *a, const VEScanLook *b);
/* How far the middle is from being a mixture of both others, in parts of
 * their difference: near 0 in a dissolve, 0.5 around a cut. */
extern double VEScanMixtureError(const VEScanLook *before,
                                 const VEScanLook *middle,
                                 const VEScanLook *after);

/* The rectangles in which two pictures differ by more than compression
 * does; at most as many as there is room for, the rest joins the last.
 * The part of the points that differ goes to share. */
extern int VEScanChanges(const VEScanPicture *a, const VEScanPicture *b,
                         VEScanBox *boxes, int room, double *share);

/* By how many points what is in the box moved up from a to b, 0 when it did
 * not just move. */
extern double VEScanScrolled(const VEScanPicture *a, const VEScanPicture *b,
                             VEScanBox box);

/* How many sides of the box are a straight edge in one of the pictures and
 * not in the other. */
extern void VEScanBorders(const VEScanPicture *a, const VEScanPicture *b,
                          VEScanBox box, int *onlyInA, int *onlyInB);

/* Whether the box holds something as fine as letters. */
extern BOOL VEScanHasTexture(const VEScanPicture *picture, VEScanBox box);

/* By how many points the whole picture moved from a to b. NO when it did
 * not move as a whole. */
extern BOOL VEScanMotion(const VEScanPicture *a, const VEScanPicture *b,
                         double *right, double *down);
