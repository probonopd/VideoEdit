/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The work of whisper.cpp: which frames are speech, and the words of a
 * piece of at most 30 seconds, with their times.
 */
#ifndef SPEECH_RECOGNITION_H
#define SPEECH_RECOGNITION_H

#include <string>
#include <vector>

struct Word
{
  std::string text;             /* begins with a space where one was said */
  double start, end;            /* seconds from the beginning of the piece */
  double confidence;            /* 0 to 1 */
};

struct Segment
{
  std::vector<Word> words;
  double start() const { return words.front().start; }
  double end() const { return words.back().end; }
  std::string text() const;
};

/* Loads the library that suits the processor; its features, or "" when
 * there is none that works. */
std::string prepareProcessor(const std::string &folder);

/* The libraries that cannot be loaded. One with a mistake in it would only
 * be passed over, and the work take ten times as long. */
std::vector<std::string> brokenLibraries(const std::string &folder);

/* Speech or not, one number from 0 to 1 for every 512 samples. */
class SpeechDetector
{
public:
  SpeechDetector(const std::string &modelPath);
  ~SpeechDetector();
  bool isLoaded() const { return context != NULL; }
  /* Appends what follows the last samples; only whole frames. */
  void judge(const float *samples, size_t count,
             std::vector<float> &probabilities);
  void forget();
private:
  struct whisper_vad_context *context;
};

class Recognition
{
public:
  Recognition(const std::string &modelPath);
  ~Recognition();
  bool isLoaded() const { return context != NULL; }

  int threads;
  std::string vocabulary;
  /* "" until it has been found out from the sound. */
  std::string language;
  double languageConfidence;
  /* Looks again at the next piece as long as it is not sure. */
  bool languageIsGiven;

  /* probabilities: those of the piece, frame by frame */
  bool recognize(const std::vector<float> &samples,
                 const std::vector<float> &probabilities,
                 std::vector<Segment> &segments);
private:
  bool findLanguage(const std::vector<float> &samples);
  bool listen(const std::vector<float> &samples,
              const std::vector<float> &probabilities,
              std::vector<Segment> &segments, bool &remarked);
  struct whisper_context *context;
};

/* The sentences of the words: a new one after its full stop, or after a
 * pause. */
std::vector<Segment> sentences(const std::vector<Segment> &segments);

#endif
