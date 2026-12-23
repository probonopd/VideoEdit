/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Read before ggml-cpu.c (see GNUmakefile). Its threads wait for each other
 * in a loop, thousands of times a second. That is quick on an idle
 * computer; when other programs need the processors, the thread waited for
 * does not run while its neighbour burns its time. Here the one that waits
 * lets others go first after a moment.
 *
 * ggml_thread_cpu_relax() is what is called in the loop. The macro renames
 * its definition, which has (void) after it, and leads the calls here.
 */
#include <sched.h>

#define ggml_thread_cpu_relax(nothing) speech_relax_##nothing(nothing)

static inline void speech_relax_void(void);

static inline void speech_relax_(void)
{
  static _Thread_local unsigned rounds;
  if (++rounds % 256 == 0)
    sched_yield();
  else
    speech_relax_void();
}
