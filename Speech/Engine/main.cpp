/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * speech-helper: recognizes the speech in one file and ends. It reads what
 * to do from standard input and writes what it hears to standard output,
 * see ../PROTOCOL.md. It has a process of its own, so that its memory goes
 * back at once, nobody is hurt when it dies, and it can be stopped and
 * continued at any moment.
 */
#include "Lines.h"
#include "Recognition.h"
#include "Sound.h"
#include "Stretches.h"
#include "whisper.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <thread>
#include <unistd.h>

struct Range
{
  double start, length;         /* 0: to the end */
};

struct Job
{
  std::string model, file, language, vocabulary;
  std::vector<Range> ranges;
  int threads = 1;
  bool inBackground = true;
};

[[noreturn]] static void fail(const char *kind, const std::string &message)
{
  sendLine({ "error", kind, message });
  _exit(1);
}

/* False when the application has gone or wants nothing. */
static bool readJob(Job &job)
{
  std::string line;
  while (readLine(line))
    {
      Fields fields = splitLine(line);
      const std::string &name = fields[0];
      if (name == "go")
        return true;
      if (name == "range" && fields.size() == 3)
        {
          Range range = { secondsFromText(fields[1]),
                          secondsFromText(fields[2]) };
          if (range.start < 0 || range.length <= 0)
            fail("failed", "Not a range: " + line);
          job.ranges.push_back(range);
        }
      else if (fields.size() != 2)
        fail("failed", "Not understood: " + line);
      else if (name == "model")
        job.model = fields[1];
      else if (name == "file")
        job.file = fields[1];
      else if (name == "language")
        job.language = fields[1];
      else if (name == "vocabulary")
        job.vocabulary = fields[1];
      else if (name == "threads")
        job.threads = std::max(1, atoi(fields[1].c_str()));
      else if (name == "priority")
        job.inBackground = fields[1] != "normal";
      else
        fail("failed", "Not understood: " + line);
    }
  return false;
}

/* Ends the process as soon as the application is gone, whatever is being
 * computed. */
static void watchApplication()
{
  std::string line;
  while (readLine(line))
    ;
  _exit(0);
}

/* Recognizes one range. done and total count over all of them. */
static void recognizeRange(const Job &job, const Range &range,
                           Recognition &recognition, SpeechDetector &detector,
                           double done, double total, std::string &told)
{
  Sound sound(job.file, range.start, range.length);
  std::vector<float> samples, probabilities;
  size_t judged = 0;            /* samples */
  double position = 0;          /* of the first sample, in the range */
  double reported = 0;
  bool atEnd = false;
  detector.forget();

  while (!atEnd || !samples.empty())
    {
      if (!atEnd)
        atEnd = !sound.read(samples, 10 * kSamplesPerSecond);
      size_t whole = samples.size() - samples.size() % kFrameSamples;
      if (atEnd)
        whole = samples.size();
      detector.judge(samples.data() + judged, whole - judged, probabilities);
      judged = whole;

      Piece piece;
      do
        {
          piece = firstPiece(probabilities, atEnd);
          if (piece.found && !piece.undecided)
            {
              size_t begin = piece.sound.begin * kFrameSamples;
              size_t end = std::min(samples.size(),
                                    piece.sound.end * kFrameSamples);
              std::vector<float> part(samples.begin() + begin,
                                      samples.begin() + end);
              std::vector<float> speaking(
                probabilities.begin() + piece.sound.begin,
                probabilities.begin() + piece.sound.end);
              std::vector<Segment> segments;
              if (!recognition.recognize(part, speaking, segments))
                fail("failed", "The recognition did not work");
              if (told != recognition.language)
                {
                  char confidence[16];
                  snprintf(confidence, sizeof confidence, "%.3f",
                           recognition.languageConfidence);
                  sendLine({ "language", recognition.language, confidence });
                  told = recognition.language;
                }
              double offset = range.start + position
                + begin / (double)kSamplesPerSecond;
              for (const Segment &segment : sentences(segments))
                {
                  sendLine({ "segment", secondsText(offset + segment.start()),
                             secondsText(offset + segment.end()),
                             recognition.language, segment.text() });
                  for (const Word &word : segment.words)
                    {
                      char confidence[16];
                      snprintf(confidence, sizeof confidence, "%.3f",
                               word.confidence);
                      sendLine({ "word", secondsText(offset + word.start),
                                 secondsText(offset + word.end), confidence,
                                 word.text });
                    }
                  sendLine({ "end" });
                }
            }
          size_t used = std::min(samples.size(), piece.next * kFrameSamples);
          samples.erase(samples.begin(), samples.begin() + used);
          probabilities.erase(probabilities.begin(),
                              probabilities.begin()
                                + std::min(probabilities.size(), piece.next));
          judged -= used;
          position += used / (double)kSamplesPerSecond;
          if (position > reported)
            {
              reported = position;
              sendLine({ "progress", secondsText(done + position),
                         secondsText(std::max(total, done + position)) });
            }
        }
      while (piece.found && !piece.undecided);
      if (atEnd)
        break;
    }
  if (!sound.succeeded())
    fail("unreadable", sound.complaint());
}

int main(int count, char **arguments)
{
  std::string folder = arguments[0];
  size_t slash = folder.rfind('/');
  folder = slash == std::string::npos ? "." : folder.substr(0, slash);

  /* ffmpeg is not always where the application's PATH points to. */
  const char *path = getenv("PATH");
  setenv("PATH", (std::string(path ? path : "")
    + ":/usr/local/bin:/usr/pkg/bin:/usr/bin:/bin").c_str(), 1);

  if (count > 1 && std::string(arguments[1]) == "--libraries")
    {
      std::vector<std::string> broken = brokenLibraries(folder);
      for (const std::string &name : broken)
        sendLine({ "broken", name });
      return broken.empty() ? 0 : 1;
    }

  std::string processor = prepareProcessor(folder);
  if (processor.empty())
    fail("notavailable", "There is no library for this processor");
  sendLine({ "hello", "1", whisper_version(), processor });
  if (count > 1 && std::string(arguments[1]) == "--check")
    return 0;

  Job job;
  if (!readJob(job))
    return 0;
  std::thread(watchApplication).detach();
  if (job.inBackground && nice(19) == -1)
    { /* It is only less polite then. */ }
  job.threads = std::min<int>(job.threads,
    std::max(1u, std::thread::hardware_concurrency()));

  double length;
  std::string message;
  if (!soundLength(job.file, length, message))
    {
      std::string missing;
      if (!canReadSound(missing))
        fail("notavailable", missing);
      fail("unreadable", message);
    }
  SpeechDetector detector(folder + "/speech-or-not.bin");
  if (!detector.isLoaded())
    fail("notavailable", "speech-or-not.bin cannot be read");
  Recognition recognition(job.model);
  if (!recognition.isLoaded())
    fail("nomodel", "The model cannot be read: " + job.model);
  recognition.threads = job.threads;
  recognition.vocabulary = job.vocabulary;
  if (!recognition.languageIsGiven && !job.language.empty())
    {
      recognition.language = job.language;
      recognition.languageIsGiven = true;
    }

  if (job.ranges.empty())
    job.ranges.push_back({ 0, 0 });
  double total = 0, done = 0;
  for (Range &range : job.ranges)
    {
      if (length > 0 && range.length > 0)
        range.length = std::min(range.length, length - range.start);
      if (range.length >= 0)
        total += range.length > 0 ? range.length : length - range.start;
    }
  std::string told = job.language;
  for (const Range &range : job.ranges)
    {
      if (range.length < 0 || (length > 0 && range.start >= length))
        continue;
      recognizeRange(job, range, recognition, detector, done, total, told);
      done += range.length > 0 ? range.length : length;
    }
  sendLine({ "done" });
  _exit(0);
}
