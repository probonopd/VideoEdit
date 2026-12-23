/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Which parts of the sound have speech, and how it is divided into pieces
 * for the recognition, which hears at most 30 seconds at a time.
 */
#ifndef SPEECH_STRETCHES_H
#define SPEECH_STRETCHES_H

#include <cstddef>
#include <vector>

/* The sound is judged in frames of 512 samples, 32 ms. */
static const int kSamplesPerSecond = 16000;
static const int kFrameSamples = 512;
static const double kFrameSeconds = kFrameSamples / (double)kSamplesPerSecond;

struct Stretch
{
  size_t begin, end;            /* frames, end not included */
};

/* The stretches with speech; probabilities has one number for each frame. */
std::vector<Stretch> speechStretches(const std::vector<float> &probabilities);

struct Piece
{
  bool found;                   /* there is speech */
  bool undecided;               /* more of the sound is needed first */
  Stretch sound;                /* what to recognize */
  size_t next;                  /* the frame to go on from; no word is cut
                                 * there. All before it is settled. */
};

/* The first piece of the frames given. Ends in a pause where there is one,
 * the longest in the second half of the time that can be recognized at
 * once, or else where speech is least likely. */
Piece firstPiece(const std::vector<float> &probabilities, bool atEnd);

#endif
