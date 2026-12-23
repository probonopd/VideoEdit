/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

/* Runs a command and returns its exit code, -1 when there is none.
 *
 * The toolkit's run loops collect every program that ends, also one that
 * system() waits for, which then has no status to return. So the shell writes
 * the code down. */
static inline int VETestShell(const char *command)
{
  char mark[] = "/tmp/ve-status.XXXXXX";
  int file = mkstemp(mark);
  if (file < 0)
    return -1;
  close(file);
  char *line = NULL;
  int code = -1;
  if (asprintf(&line, "(%s\n); echo $? > '%s'", command, mark) >= 0)
    {
      (void)!system(line);
      free(line);
      FILE *said = fopen(mark, "r");
      if (said != NULL)
        {
          if (fscanf(said, "%d", &code) != 1)
            code = -1;
          fclose(said);
        }
    }
  unlink(mark);
  return code;
}
