/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Fixture generation for the workers tests. Every test process gets its
 * own /tmp/opencode/w<pid> directory so parallel runs never collide; media
 * is produced with the ffmpeg CLI because that is what the import pipeline
 * itself round-trips against. */

#import <Foundation/Foundation.h>

/* Creates the per-process fixture dir on first use and returns it. */
NSString *WEFixtureDir(void);

/* 3 s red video, 320x240@25 with a full-scale 440 Hz sine track. */
NSString *WEVideoWithSine(void);

/* 2 s blue video with a silent (anullsrc) audio track - audio-bearing but
 * quiet, exercising waveform generation on video files. */
NSString *WESilentVideo(void);

/* 2 s full-scale 440 Hz sine wav. */
NSString *WESineWAV(void);

/* 2 s digital-silence wav. */
NSString *WESilenceWAV(void);

/* 64x64 green png. */
NSString *WEPNG(void);

/* 7 KiB of random bytes named .mp4 - undecodable garbage. */
NSString *WECorruptMP4(void);

/* Removes the whole per-process fixture tree (call at test end). */
void WECleanupFixtures(void);
