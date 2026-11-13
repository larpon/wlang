// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Header decls for `backend_aaudio_shim.c`

#ifndef W_AUDIO_BACKEND_AAUDIO_SHIM_H
#define W_AUDIO_BACKEND_AAUDIO_SHIM_H

#include <stdint.h>

// aa_process_fn renders `frames` interleaved frames into `output` or receives them in `input`.
typedef void (*aa_process_fn)(void *user, void *output, void *input, int32_t frames);
// aa_notify_fn receives an `AA_EVENT_*` of a stream.
typedef void (*aa_notify_fn)(void *user, int32_t event);

#define AA_EVENT_REROUTED 1
#define AA_EVENT_ERROR 2

// formats are the values of the `audio.Format` enum
#define AA_FORMAT_S16 2
#define AA_FORMAT_S24 3
#define AA_FORMAT_S32 4
#define AA_FORMAT_F32 5

struct AAStreamInfo {
	int32_t format;
	int32_t channels;
	int32_t sample_rate;
	int32_t period_frames;
	int32_t periods;
	char error[256];
};

int32_t aa_load(void);
void aa_unload(void);
void *aa_open(int32_t is_capture, int32_t device_id, int32_t format, int32_t channels, int32_t sample_rate,
	int32_t period_frames, int32_t period_ms, int32_t periods, int32_t is_exclusive, int32_t is_low_latency,
	aa_process_fn process, aa_notify_fn notify, void *user, struct AAStreamInfo *info);
int32_t aa_start(void *stream);
int32_t aa_stop(void *stream);
void aa_close(void *stream);
const char *aa_result_text(int32_t result);

#endif
