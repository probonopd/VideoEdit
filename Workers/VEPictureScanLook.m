/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEPictureScanLook.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

/* What compression changes at most in a picture of the screen. */
static const int kNoticeable = 18;
static const int kCell = 8;

void VEScanLookAt(const VEScanPicture *picture, VEScanLook *look)
{
  look->right = look->down = 0.0;
  int width = picture->width, height = picture->height;
  size_t points = (size_t)width * height;
  const unsigned char *y = picture->y;
  memset(look, 0, sizeof *look);
  look->time = picture->time;

  unsigned int exact[256] = { 0 };
  double sum = 0.0;
  for (size_t i = 0; i < points; i++)
    exact[y[i]]++;
  unsigned int black = 0, white = 0, brightest = 0;
  for (int i = 0; i < 256; i++)
    {
      look->tones[i >> 3] += exact[i];
      sum += (double)i * exact[i];
      if (i <= 28)
        black += exact[i];
      if (i >= 230)
        white += exact[i];
    }
  for (int i = 255; i >= 0 && brightest < points / 10; i--)
    {
      brightest += exact[i];
      look->high = i;
    }
  look->mean = sum / points;
  look->black = black / (double)points;
  look->white = white / (double)points;
  for (size_t i = 0; i < points / 4; i++)
    {
      look->tones[32 + (picture->cb[i] >> 3)]++;
      look->tones[64 + (picture->cr[i] >> 3)]++;
    }
  /* Paper and buttons have one brightness; a sky has many, however even
   * compression makes it. */
  BOOL frequent[256] = { NO };
  for (int turn = 0; turn < 4; turn++)
    {
      int most = 29;
      for (int i = 29; i < 256; i++)
        if (!frequent[i] && (frequent[most] || exact[i] > exact[most]))
          most = i;
      frequent[most] = YES;
    }
  size_t flat = 0;
  for (int row = 0; row < height - 1; row++)
    {
      const unsigned char *a = y + row * width;
      for (int x = 0; x < width - 1; x++)
        flat += a[x] == a[x + 1] && a[x] == a[x + width] && frequent[a[x]];
    }
  look->flat = flat / (double)points;

  for (int gy = 0; gy < kVELookHeight; gy++)
    for (int gx = 0; gx < kVELookWidth; gx++)
      {
        int top = gy * height / kVELookHeight;
        int left = gx * width / kVELookWidth;
        int bottom = MAX(top + 1, (gy + 1) * height / kVELookHeight);
        int right = MAX(left + 1, (gx + 1) * width / kVELookWidth);
        unsigned int cell = 0;
        for (int row = top; row < bottom; row++)
          for (int x = left; x < right; x++)
            cell += y[row * width + x];
        look->grid[gy * kVELookWidth + gx] =
          cell / ((bottom - top) * (right - left));
      }
}

double VEScanToneLikeness(const VEScanLook *a, const VEScanLook *b)
{
  double alike = 0.0;
  for (int part = 0; part < 3; part++)
    {
      double both = 0.0, all = 0.0;
      for (int i = part * 32; i < part * 32 + 32; i++)
        {
          both += MIN(a->tones[i], b->tones[i]);
          all += a->tones[i];
        }
      alike += both / all / 3.0;
    }
  return alike;
}

double VEScanFormLikeness(const VEScanLook *a, const VEScanLook *b)
{
  const int count = kVELookWidth * kVELookHeight;
  double sa = 0, sb = 0, aa = 0, bb = 0, ab = 0;
  for (int i = 0; i < count; i++)
    {
      double x = a->grid[i], y = b->grid[i];
      sa += x;
      sb += y;
      aa += x * x;
      bb += y * y;
      ab += x * y;
    }
  double va = count * aa - sa * sa, vb = count * bb - sb * sb;
  /* Two empty pictures have no forms in which they could differ. */
  double least = (double)count * count;
  if (va < least && vb < least)
    return 1.0;
  return (count * ab - sa * sb) / sqrt(MAX(va, least) * MAX(vb, least));
}

double VEScanDifference(const VEScanLook *a, const VEScanLook *b)
{
  int sum = 0;
  for (int i = 0; i < kVELookWidth * kVELookHeight; i++)
    sum += abs(a->grid[i] - b->grid[i]);
  return sum / (double)(kVELookWidth * kVELookHeight);
}

double VEScanMixtureError(const VEScanLook *before, const VEScanLook *middle,
                          const VEScanLook *after)
{
  /* The part of the second picture that fits best, then what is left. */
  double up = 0.0, down = 0.0;
  const int count = kVELookWidth * kVELookHeight;
  for (int i = 0; i < count; i++)
    {
      double d = after->grid[i] - before->grid[i];
      up += d * (middle->grid[i] - before->grid[i]);
      down += d * d;
    }
  if (down <= 0.0)
    return 1.0;
  double part = up / down;
  /* Nearly one of both is no mixture. */
  if (part < 0.25 || part > 0.75)
    return 0.5;
  double left = 0.0, all = 0.0;
  for (int i = 0; i < count; i++)
    {
      double d = after->grid[i] - before->grid[i];
      left += fabs(middle->grid[i] - before->grid[i] - part * d);
      all += fabs(d);
    }
  return left / all;
}

int VEScanChanges(const VEScanPicture *a, const VEScanPicture *b,
                  VEScanBox *boxes, int room, double *share)
{
  int width = a->width, height = a->height;
  int columns = (width + kCell - 1) / kCell;
  int rows = (height + kCell - 1) / kCell;
  VEScanBox *cells = calloc((size_t)columns * rows, sizeof *cells);
  int *next = malloc(sizeof(int) * columns * rows);
  size_t changed = 0;
  for (int y = 0; y < height; y++)
    {
      const unsigned char *p = a->y + (size_t)y * width;
      const unsigned char *q = b->y + (size_t)y * width;
      int half = MIN(y / 2, height / 2 - 1) * (width / 2);
      const unsigned char *pb = a->cb + half, *qb = b->cb + half;
      const unsigned char *pr = a->cr + half, *qr = b->cr + half;
      for (int x = 0; x < width; x++)
        {
          if (abs(p[x] - q[x]) <= kNoticeable
              && abs(pb[x / 2] - qb[x / 2]) <= kNoticeable
              && abs(pr[x / 2] - qr[x / 2]) <= kNoticeable)
            continue;
          VEScanBox *cell = cells + (y / kCell) * columns + x / kCell;
          if (cell->changed == 0)
            *cell = (VEScanBox){ x, y, x + 1, y + 1, 0 };
          cell->left = MIN(cell->left, x);
          cell->right = MAX(cell->right, x + 1);
          cell->bottom = y + 1;
          cell->changed++;
          changed++;
        }
    }
  if (share != NULL)
    *share = changed / ((double)width * height);

  /* Cells that touch, or have one empty cell between them, belong
   * together. */
  int count = 0;
  for (int start = 0; start < columns * rows; start++)
    {
      if (cells[start].changed == 0)
        continue;
      VEScanBox box = cells[start];
      cells[start].changed = 0;
      int waiting = 0;
      next[waiting++] = start;
      while (waiting > 0)
        {
          int cell = next[--waiting];
          for (int y = MAX(0, cell / columns - 2);
               y <= MIN(rows - 1, cell / columns + 2); y++)
            for (int x = MAX(0, cell % columns - 2);
                 x <= MIN(columns - 1, cell % columns + 2); x++)
              {
                VEScanBox *other = cells + y * columns + x;
                if (other->changed == 0)
                  continue;
                box.left = MIN(box.left, other->left);
                box.top = MIN(box.top, other->top);
                box.right = MAX(box.right, other->right);
                box.bottom = MAX(box.bottom, other->bottom);
                box.changed += other->changed;
                other->changed = 0;
                next[waiting++] = y * columns + x;
              }
        }
      if (count < room)
        boxes[count++] = box;
      else
        {
          VEScanBox *last = boxes + room - 1;
          last->left = MIN(last->left, box.left);
          last->top = MIN(last->top, box.top);
          last->right = MAX(last->right, box.right);
          last->bottom = MAX(last->bottom, box.bottom);
          last->changed += box.changed;
        }
    }
  free(cells);
  free(next);
  return count;
}

/* The average difference when b shows what was "half" halves of a point
 * further down in a. A step of more than one leaves out points across. */
static double ShiftError(const VEScanPicture *a, const VEScanPicture *b,
                         VEScanBox box, int half, int step)
{
  int width = a->width, whole = half >> 1, part = half & 1;
  int top = MAX(box.top, box.top - whole);
  int bottom = MIN(box.bottom, box.bottom - whole - part);
  unsigned long sum = 0, count = 0;
  for (int y = top; y < bottom; y++)
    {
      const unsigned char *q = b->y + (size_t)y * width;
      const unsigned char *p = a->y + (size_t)(y + whole) * width;
      const unsigned char *r = p + part * width;
      for (int x = box.left; x < box.right; x += step, count++)
        sum += abs(q[x] - ((p[x] + r[x] + 1) >> 1));
    }
  return count == 0 ? HUGE_VAL : sum / (double)count;
}

double VEScanScrolled(const VEScanPicture *a, const VEScanPicture *b,
                      VEScanBox box)
{
  int height = box.bottom - box.top;
  int most = height * 3 / 4;
  double still = ShiftError(a, b, box, 0, 1);
  double best = HUGE_VAL;
  int found = 0;
  for (int half = -2 * most; half <= 2 * most; half++)
    {
      if (abs(half) < 2)
        continue;
      double error = ShiftError(a, b, box, half, 7);
      if (error < best)
        {
          best = error;
          found = half;
        }
    }
  /* Lines of text look alike: the other direction must not fit as well. */
  best = ShiftError(a, b, box, found, 1);
  double other = ShiftError(a, b, box, -found, 1);
  if (best > still * 0.5 || best > other * 0.65)
    return 0.0;
  return found / 2.0;
}

/* The part of a side of the box along which there is an edge. */
static double EdgeOfSide(const VEScanPicture *picture, VEScanBox box,
                         int side, int away)
{
  int width = picture->width, height = picture->height;
  BOOL upright = side < 2;
  int from = upright ? box.top : box.left;
  int to = upright ? box.bottom : box.right;
  int at = (side == 0 ? box.left : side == 1 ? box.right
            : side == 2 ? box.top : box.bottom) + away;
  if (at < 1 || at > (upright ? width : height) - 1)
    return 0.0;
  /* The corners may be round. */
  int corner = (to - from) / 10;
  int edge = 0, count = 0;
  for (int i = from + corner; i < to - corner; i++)
    {
      const unsigned char *p = upright
        ? picture->y + (size_t)i * width + at
        : picture->y + (size_t)at * width + i;
      edge += abs(p[0] - p[upright ? -1 : -width]) >= 8;
      count++;
    }
  return count == 0 ? 0.0 : edge / (double)count;
}

void VEScanBorders(const VEScanPicture *a, const VEScanPicture *b,
                   VEScanBox box, int *onlyInA, int *onlyInB)
{
  *onlyInA = *onlyInB = 0;
  for (int side = 0; side < 4; side++)
    {
      double inA = 0.0, inB = 0.0;
      for (int away = -2; away <= 2; away++)
        {
          inA = MAX(inA, EdgeOfSide(a, box, side, away));
          inB = MAX(inB, EdgeOfSide(b, box, side, away));
        }
      if (inA >= 0.7 && inB < 0.6)
        (*onlyInA)++;
      if (inB >= 0.7 && inA < 0.6)
        (*onlyInB)++;
    }
}

BOOL VEScanHasTexture(const VEScanPicture *picture, VEScanBox box)
{
  int width = picture->width, columns = 0;
  for (int x = MAX(1, box.left); x < box.right; x++)
    {
      int steps = 0;
      for (int y = box.top; y < box.bottom; y++)
        {
          const unsigned char *p = picture->y + (size_t)y * width + x;
          steps += abs(p[0] - p[-1]) >= 10;
        }
      columns += steps > 0;
    }
  return columns * 2 >= box.right - box.left;
}

/* Where one profile lies in the other, to a fraction of a point. */
static double ProfileShift(const double *a, const double *b, int count,
                           int most, double *gain)
{
  double *errors = malloc((2 * most + 1) * sizeof(double));
  int best = 0;
  for (int shift = -most; shift <= most; shift++)
    {
      double sum = 0.0;
      int from = MAX(0, shift), to = MIN(count, count + shift);
      for (int i = from; i < to; i++)
        sum += fabs(b[i] - a[i - shift]);
      errors[shift + most] = sum / (to - from);
      if (errors[shift + most] < errors[best + most])
        best = shift;
    }
  double fine = best, middle = errors[best + most];
  if (best > -most && best < most)
    {
      double before = errors[best + most - 1], after = errors[best + most + 1];
      double slope = MAX(before, after) - middle;
      if (slope > 0.0)
        fine += (before - after) / (2.0 * slope);
    }
  *gain = errors[most] > 0.0 ? middle / errors[most] : 1.0;
  free(errors);
  return fine;
}

BOOL VEScanMotion(const VEScanPicture *a, const VEScanPicture *b,
                  double *right, double *down)
{
  int width = a->width, height = a->height;
  double *sums = calloc((size_t)(width + height) * 2, sizeof(double));
  double *columnsA = sums, *columnsB = sums + width;
  double *rowsA = sums + 2 * width, *rowsB = rowsA + height;
  unsigned int *counts = calloc((size_t)width * 2, sizeof *counts);
  for (int y = 0; y < height; y++)
    {
      const unsigned char *p = a->y + y * width, *q = b->y + y * width;
      unsigned int rowA = 0, rowB = 0;
      for (int x = 0; x < width; x++)
        {
          counts[x] += p[x];
          rowA += p[x];
        }
      for (int x = 0; x < width; x++)
        {
          counts[width + x] += q[x];
          rowB += q[x];
        }
      rowsA[y] = rowA / (double)width;
      rowsB[y] = rowB / (double)width;
    }
  for (int x = 0; x < width; x++)
    {
      columnsA[x] = counts[x] / (double)height;
      columnsB[x] = counts[width + x] / (double)height;
    }
  free(counts);
  /* Only how the profile changes counts, not how bright it is. */
  for (int i = width - 1; i > 0; i--)
    {
      columnsA[i] -= columnsA[i - 1];
      columnsB[i] -= columnsB[i - 1];
    }
  for (int i = height - 1; i > 0; i--)
    {
      rowsA[i] -= rowsA[i - 1];
      rowsB[i] -= rowsB[i - 1];
    }
  columnsA[0] = columnsB[0] = rowsA[0] = rowsB[0] = 0.0;
  double gain;
  *right = ProfileShift(columnsA, columnsB, width, width / 8, &gain);
  *down = ProfileShift(rowsA, rowsB, height, height / 8, &gain);
  free(sums);

  /* The picture itself has to agree. */
  int dx = (int)lround(*right), dy = (int)lround(*down);
  if (dx == 0 && dy == 0)
    return YES;
  double moved = 0.0, still = 0.0;
  for (int y = MAX(0, dy); y < MIN(height, height + dy); y += 2)
    for (int x = MAX(0, dx); x < MIN(width, width + dx); x += 2)
      {
        int q = b->y[y * width + x];
        moved += abs(q - a->y[(y - dy) * width + x - dx]);
        still += abs(q - a->y[y * width + x]);
      }
  return moved < still * 0.75;
}
