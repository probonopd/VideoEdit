/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMLTRuntime.h"

#include <framework/mlt.h>
#include <pthread.h>

static void VEMLTBootstrapFactory(void)
{
  /* NULL lets MLT locate its modules from the compiled-in default path;
   * the factory is ref-counted and stays alive for the process lifetime. */
  mlt_factory_init(NULL);
}

void VEMLTEnsureRuntime(void)
{
  static pthread_once_t once = PTHREAD_ONCE_INIT;
  pthread_once(&once, VEMLTBootstrapFactory);
}
