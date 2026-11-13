// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Header decls for `backend_emscripten_shim.c`

#ifndef W_AUDIO_BACKEND_EMSCRIPTEN_SHIM_H
#define W_AUDIO_BACKEND_EMSCRIPTEN_SHIM_H

#include <stdint.h>

// em_process_fn renders `frames` interleaved `f32` frames into `output` or receives them in `input`.
typedef void (*em_process_fn)(void *user, void *output, void *input, int32_t frames);
// em_notify_fn receives an `EM_EVENT_*` of a stream.
typedef void (*em_notify_fn)(void *user, int32_t event);

#define EM_EVENT_UNLOCKED 1
#define EM_EVENT_ERROR 2

struct EmStreamInfo {
	int32_t channels;
	int32_t sample_rate;
	int32_t period_frames;
	char error[256];
};

int32_t em_audio_is_supported(void);
void *em_audio_open(int32_t is_capture, int32_t channels, int32_t sample_rate, int32_t period_frames,
	em_process_fn process, em_notify_fn notify, void *user, struct EmStreamInfo *info);
void em_audio_start(void *stream);
void em_audio_stop(void *stream);
void em_audio_close(void *stream);

#endif
