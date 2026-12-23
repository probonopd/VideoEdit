/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include "Stretches.h"

#include <algorithm>

static size_t frames(double seconds)
{
  return (size_t)(seconds / kFrameSeconds + 0.5);
}

/* Speech begins at the first number and ends at the second, so that it does
 * not flicker. */
static const float kBegins = 0.5f;
static const float kEnds = 0.35f;
/* A gap between two sounds of one word is no pause. */
static const double kShortestPause = 0.3;
/* A click is no speech. */
static const double kShortestSpeech = 0.1;
/* Soft beginnings and ends of words that were not heard as speech. */
static const double kMargin = 0.2;
/* One second less than the recognition can take. */
static const double kLongestPiece = 29;

std::vector<Stretch> speechStretches(const std::vector<float> &probabilities)
{
  std::vector<Stretch> found;
  bool inside = false;
  Stretch now = { 0, 0 };
  for (size_t i = 0; i < probabilities.size(); i++)
    {
      float p = probabilities[i];
      if (!inside && p >= kBegins)
        {
          inside = true;
          now.begin = i;
        }
      if (inside && p >= kEnds)
        now.end = i + 1;
      if (inside && (i + 1 == probabilities.size()
                     || i + 1 - now.end >= frames(kShortestPause)))
        {
          if (now.end - now.begin >= frames(kShortestSpeech))
            found.push_back(now);
          inside = false;
        }
    }
  return found;
}

/* Where to divide the frames from first to last. */
static size_t bestCut(const std::vector<float> &probabilities,
                      const std::vector<Stretch> &speech,
                      size_t first, size_t last)
{
  size_t cut = 0, longest = 0;
  for (size_t i = 0; i < speech.size(); i++)
    {
      size_t begin = std::max(speech[i].end, first);
      size_t end = i + 1 < speech.size() ? speech[i + 1].begin
        : probabilities.size();
      end = std::min(end, last);
      if (end > begin && end - begin >= longest)
        {
          longest = end - begin;
          cut = begin + (end - begin) / 2;
        }
    }
  if (longest > 0)
    return cut;

  /* Nobody took a breath: the third of a second that is least like speech. */
  size_t width = frames(0.3);
  float least = -1;
  for (size_t i = first; i + width <= last; i++)
    {
      float sum = 0;
      for (size_t j = i; j < i + width; j++)
        sum += probabilities[j];
      if (least < 0 || sum <= least)
        {
          least = sum;
          cut = i + width / 2;
        }
    }
  return cut;
}

Piece firstPiece(const std::vector<float> &probabilities, bool atEnd)
{
  size_t margin = frames(kMargin), longest = frames(kLongestPiece);
  size_t count = probabilities.size();
  std::vector<Stretch> speech = speechStretches(probabilities);
  Piece piece = { false, false, { 0, 0 }, count };

  if (speech.empty())
    {
      /* A word may begin in what was heard last. */
      size_t kept = margin + frames(kShortestSpeech) + frames(kShortestPause);
      if (!atEnd)
        piece.next = count > kept ? count - kept : 0;
      return piece;
    }

  piece.found = true;
  size_t begin = speech[0].begin;
  piece.sound.begin = begin > margin ? begin - margin : 0;
  size_t limit = piece.sound.begin + longest;
  if (count < limit && !atEnd)
    {
      piece.undecided = true;
      piece.next = piece.sound.begin;
      return piece;
    }
  if (count > limit)
    piece.next = bestCut(probabilities, speech,
                         piece.sound.begin + longest / 2, limit);
  for (const Stretch &stretch : speech)
    if (stretch.begin < piece.next)
      piece.sound.end = std::min(piece.next, stretch.end + margin);
  return piece;
}
