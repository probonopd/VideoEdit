/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Process-wide MLT runtime bootstrap shared by the engine layer. The MLT
 * factory must be initialized exactly once per process before any service
 * is created; keeping that in one place stops every entry point from
 * having to remember it (and from racing worker threads against each
 * other on first use). */

void VEMLTEnsureRuntime(void);
