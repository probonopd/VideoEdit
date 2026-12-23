/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMLTRuntime.h"

#include <framework/mlt.h>
#ifdef __GLIBC__
#include <malloc.h>
#endif
#include <pthread.h>

/* Every sound mix of MLT asks for 12 MB of empty memory, of which it uses
 * next to nothing. glibc gives such blocks from its heap once a few have
 * been freed, and then has to clear them, so that a film with fifty
 * dissolves held 600 MB and cleared them at every edit. Told a limit, it
 * takes large blocks from the system, which are empty until used, and gives
 * them back when they are freed. Pictures are such blocks too: in the heap
 * the holes they left behind made up a quarter of its memory. */
static void VEKeepLargeBlocksOutOfHeap(void)
{
#ifdef __GLIBC__
  mallopt(M_MMAP_THRESHOLD, 1024 * 1024);
#endif
}

static void VEMLTBootstrapFactory(void)
{
  VEKeepLargeBlocksOutOfHeap();
  /* NULL lets MLT locate its modules from the compiled-in default path;
   * the factory is ref-counted and stays alive for the process lifetime. */
  mlt_factory_init(NULL);
}

void VEMLTEnsureRuntime(void)
{
  static pthread_once_t once = PTHREAD_ONCE_INIT;
  pthread_once(&once, VEMLTBootstrapFactory);
}
