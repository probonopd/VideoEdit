/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The sound of any file ffmpeg reads, as the recognition wants it.
 */
#ifndef SPEECH_SOUND_H
#define SPEECH_SOUND_H

#include <string>
#include <sys/types.h>
#include <vector>

/* A program whose output is read; what it says of errors is kept. */
class Program
{
public:
  Program(const std::vector<std::string> &arguments);
  ~Program();
  /* Up to size bytes; 0 at the end, -1 when the program did not start. */
  ssize_t read(char *buffer, size_t size);
  /* After the end: whether the program was content. */
  bool succeeded();
  /* The last line it wrote to its error output. */
  std::string complaint() const;
private:
  pid_t process;
  int output, errors, status;
  std::string said;
};

/* Whether ffmpeg and ffprobe are there. */
bool canReadSound(std::string &message);

/* The length of the file in seconds, 0 when it is not known. False when the
 * file has no sound or cannot be read; message then says why. */
bool soundLength(const std::string &path, double &seconds,
                 std::string &message);

/* One stretch of the sound of a file, kSamplesPerSecond numbers a second, mono. Times
 * are those of the file: where the sound begins late or has a gap there is
 * silence. */
class Sound
{
public:
  /* length 0: to the end */
  Sound(const std::string &path, double start, double length);
  /* Appends up to count numbers; false when there are no more. */
  bool read(std::vector<float> &samples, size_t count);
  bool succeeded() { return program.succeeded(); }
  std::string complaint() const { return program.complaint(); }
private:
  Program program;
  std::string rest;
};

#endif
