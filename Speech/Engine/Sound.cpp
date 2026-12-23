/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include "Sound.h"
#include "Lines.h"

#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <poll.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

Program::Program(const std::vector<std::string> &arguments)
  : process(-1), output(-1), errors(-1), status(-1)
{
  int out[2], err[2];
  if (pipe(out) != 0)
    return;
  if (pipe(err) != 0)
    {
      close(out[0]);
      close(out[1]);
      return;
    }
  for (int end : { out[0], out[1], err[0], err[1] })
    fcntl(end, F_SETFD, FD_CLOEXEC);

  posix_spawn_file_actions_t actions;
  posix_spawn_file_actions_init(&actions);
  posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0);
  posix_spawn_file_actions_adddup2(&actions, out[1], 1);
  posix_spawn_file_actions_adddup2(&actions, err[1], 2);
  /* The pipe that breaks ends ffmpeg when this process is gone. */
  posix_spawnattr_t attributes;
  posix_spawnattr_init(&attributes);
  sigset_t normal;
  sigemptyset(&normal);
  sigaddset(&normal, SIGPIPE);
  posix_spawnattr_setsigdefault(&attributes, &normal);
  posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETSIGDEF);

  std::vector<char *> words;
  for (const std::string &argument : arguments)
    words.push_back(const_cast<char *>(argument.c_str()));
  words.push_back(NULL);
  int error = posix_spawnp(&process, words[0], &actions, &attributes,
                           words.data(), environ);
  posix_spawn_file_actions_destroy(&actions);
  posix_spawnattr_destroy(&attributes);
  close(out[1]);
  close(err[1]);
  output = out[0];
  errors = err[0];
  if (error != 0)
    {
      process = -1;
      said = arguments[0] + ": " + strerror(error);
    }
}

Program::~Program()
{
  if (output >= 0)
    close(output);
  if (errors >= 0)
    close(errors);
  succeeded();
}

ssize_t Program::read(char *buffer, size_t size)
{
  if (process < 0)
    return -1;
  while (output >= 0 || errors >= 0)
    {
      struct pollfd ends[2] = { { output, POLLIN, 0 }, { errors, POLLIN, 0 } };
      if (poll(ends, 2, -1) < 0)
        {
          if (errno == EINTR)
            continue;
          break;
        }
      if (errors >= 0 && ends[1].revents)
        {
          char text[1024];
          ssize_t n = ::read(errors, text, sizeof text);
          if (n > 0)
            {
              said.append(text, n);
              if (said.size() > 8192)
                said.erase(0, said.size() - 8192);
            }
          else if (n == 0 || errno != EINTR)
            {
              close(errors);
              errors = -1;
            }
        }
      if (output >= 0 && ends[0].revents)
        {
          ssize_t n = ::read(output, buffer, size);
          if (n > 0)
            return n;
          if (n == 0 || errno != EINTR)
            {
              close(output);
              output = -1;
            }
        }
    }
  return 0;
}

bool Program::succeeded()
{
  if (process >= 0)
    {
      while (waitpid(process, &status, 0) < 0 && errno == EINTR)
        ;
      process = -1;
    }
  return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

std::string Program::complaint() const
{
  size_t end = said.find_last_not_of("\r\n ");
  if (end == std::string::npos)
    return "";
  size_t begin = said.find_last_of("\r\n", end);
  begin = begin == std::string::npos ? 0 : begin + 1;
  return said.substr(begin, end - begin + 1);
}

bool canReadSound(std::string &message)
{
  for (const char *name : { "ffprobe", "ffmpeg" })
    {
      Program program({ name, "-version" });
      char buffer[1024];
      ssize_t n;
      while ((n = program.read(buffer, sizeof buffer)) > 0)
        ;
      if (n < 0 || !program.succeeded())
        {
          message = std::string(name) + " does not work";
          return false;
        }
    }
  return true;
}

/* A name that begins with a dash or looks like an address is a file, too. */
static std::string fileArgument(const std::string &path)
{
  return "file:" + path;
}

bool soundLength(const std::string &path, double &seconds,
                 std::string &message)
{
  Program probe({ "ffprobe", "-v", "error", "-select_streams", "a:0",
                  "-show_entries", "stream=codec_type:format=duration",
                  "-of", "default=noprint_wrappers=1", fileArgument(path) });
  std::string text;
  char buffer[1024];
  ssize_t n;
  while ((n = probe.read(buffer, sizeof buffer)) > 0)
    text.append(buffer, n);
  seconds = 0;
  if (n < 0 || !probe.succeeded())
    {
      message = probe.complaint();
      return false;
    }
  if (text.find("codec_type=audio") == std::string::npos)
    {
      message = "The file has no sound";
      return false;
    }
  size_t found = text.find("duration=");
  if (found != std::string::npos)
    {
      found += 9;
      double given = secondsFromText(
        text.substr(found, text.find('\n', found) - found));
      seconds = given > 0 ? given : 0;
    }
  return true;
}

/* As this processor writes its numbers. */
#if __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
static const char * const kNumbers = "f32be";
#else
static const char * const kNumbers = "f32le";
#endif

static std::vector<std::string> readingArguments(const std::string &path,
                                                 double start, double length)
{
  std::vector<std::string> words = { "ffmpeg", "-nostdin", "-v", "error" };
  if (start > 0)
    words.insert(words.end(), { "-ss", secondsText(start) });
  if (length > 0)
    words.insert(words.end(), { "-t", secondsText(length) });
  words.insert(words.end(), {
    "-i", fileArgument(path), "-map", "0:a:0", "-vn", "-sn", "-dn",
    "-af", "aresample=16000:async=1:first_pts=0",
    "-ac", "1", "-ar", "16000", "-f", kNumbers, "pipe:1" });
  return words;
}

Sound::Sound(const std::string &path, double start, double length)
  : program(readingArguments(path, start, length))
{
}

bool Sound::read(std::vector<float> &samples, size_t count)
{
  char buffer[65536];
  size_t wanted = count * sizeof(float);
  size_t got = 0;
  while (got < wanted)
    {
      size_t room = std::min(sizeof buffer, wanted - got);
      ssize_t n = program.read(buffer, room);
      if (n <= 0)
        break;
      rest.append(buffer, n);
      got += n;
    }
  size_t whole = rest.size() / sizeof(float);
  size_t before = samples.size();
  samples.resize(before + whole);
  memcpy(samples.data() + before, rest.data(), whole * sizeof(float));
  rest.erase(0, whole * sizeof(float));
  return got == wanted;
}
