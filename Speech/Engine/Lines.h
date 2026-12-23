/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The lines the helper and the application write to each other; what they
 * mean is in ../PROTOCOL.md.
 */
#ifndef SPEECH_LINES_H
#define SPEECH_LINES_H

#include <string>
#include <vector>

typedef std::vector<std::string> Fields;

/* Fields are separated by tabs. A tab, a line end or a backslash inside of
 * a field is written \t, \n, \r or \\. */
std::string joinFields(const Fields &fields);
Fields splitLine(const std::string &line);

/* Seconds with three decimals and a point, whatever the language is. */
std::string secondsText(double seconds);
/* The other way round; -1 for what is not a number. */
double secondsFromText(const std::string &text);

/* Writes a line to the application, which is all standard output is for.
 * The process ends when nobody reads any more. */
void sendLine(const Fields &fields);

/* The next line from the application, without its end; false at the end. */
bool readLine(std::string &line);

#endif
