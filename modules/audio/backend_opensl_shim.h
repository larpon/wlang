// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Header decls for `backend_opensl_shim.c`

#ifndef W_AUDIO_BACKEND_OPENSL_SHIM_H
#define W_AUDIO_BACKEND_OPENSL_SHIM_H

#include <stdint.h>

// sl_process_fn renders `frames` interleaved frames into `output` or receives them in `input`.
typedef void (*sl_process_fn)(void *user, void *output, void *input, int32_t frames);

// formats are the values of the `audio.Format` enum
#define SL_SHIM_FORMAT_S16 2
#define SL_SHIM_FORMAT_F32 5

struct SLStreamInfo {
	int32_t format;
	int32_t channels;
	int32_t sample_rate;
	int32_t period_frames;
	int32_t periods;
	char error[256];
};

void *sl_engine_new(char *error, int32_t error_cap);
void sl_engine_free(void *engine);
void *sl_open(void *engine, int32_t is_capture, int32_t format, int32_t channels, int32_t sample_rate,
	int32_t period_frames, int32_t periods, sl_process_fn process, void *user, struct SLStreamInfo *info);
int32_t sl_start(void *stream);
int32_t sl_stop(void *stream);
void sl_close(void *stream);

#endif
