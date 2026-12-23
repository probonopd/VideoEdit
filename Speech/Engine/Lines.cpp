/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include "Lines.h"

#include <cerrno>
#include <cmath>
#include <cstdio>
#include <unistd.h>

std::string joinFields(const Fields &fields)
{
  std::string line;
  for (size_t i = 0; i < fields.size(); i++)
    {
      if (i > 0)
        line += '\t';
      for (char c : fields[i])
        switch (c)
          {
            case '\t': line += "\\t"; break;
            case '\n': line += "\\n"; break;
            case '\r': line += "\\r"; break;
            case '\\': line += "\\\\"; break;
            default: line += c;
          }
    }
  return line;
}

Fields splitLine(const std::string &line)
{
  Fields fields(1);
  for (size_t i = 0; i < line.size(); i++)
    {
      char c = line[i];
      if (c == '\t')
        fields.push_back("");
      else if (c == '\\' && i + 1 < line.size())
        {
          char next = line[++i];
          fields.back() += next == 't' ? '\t' : next == 'n' ? '\n'
            : next == 'r' ? '\r' : next;
        }
      else
        fields.back() += c;
    }
  return fields;
}

std::string secondsText(double seconds)
{
  long long thousandths = llround(seconds * 1000);
  char text[40];
  bool negative = thousandths < 0;
  if (negative)
    thousandths = -thousandths;
  snprintf(text, sizeof text, "%s%lld.%03lld", negative ? "-" : "",
           thousandths / 1000, thousandths % 1000);
  return text;
}

double secondsFromText(const std::string &text)
{
  double value = 0, parts = 1;
  bool point = false, digit = false;
  for (char c : text)
    {
      if (c == '.' && !point)
        point = true;
      else if (c < '0' || c > '9')
        return -1;
      else
        {
          digit = true;
          value = value * 10 + (c - '0');
          if (point)
            parts *= 10;
        }
    }
  return digit ? value / parts : -1;
}

void sendLine(const Fields &fields)
{
  std::string line = joinFields(fields) + "\n";
  size_t sent = 0;
  while (sent < line.size())
    {
      ssize_t n = write(STDOUT_FILENO, line.data() + sent, line.size() - sent);
      if (n < 0 && errno == EINTR)
        continue;
      if (n <= 0)
        _exit(0);
      sent += n;
    }
}

bool readLine(std::string &line)
{
  static std::string waiting;
  for (;;)
    {
      size_t end = waiting.find('\n');
      if (end != std::string::npos)
        {
          line = waiting.substr(0, end);
          waiting.erase(0, end + 1);
          return true;
        }
      char buffer[4096];
      ssize_t n = read(STDIN_FILENO, buffer, sizeof buffer);
      if (n < 0 && errno == EINTR)
        continue;
      if (n <= 0)
        return false;
      waiting.append(buffer, n);
    }
}
