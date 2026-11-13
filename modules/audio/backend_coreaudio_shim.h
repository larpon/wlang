// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Header decls for `backend_coreaudio_shim.c`

#ifndef W_AUDIO_BACKEND_COREAUDIO_SHIM_H
#define W_AUDIO_BACKEND_COREAUDIO_SHIM_H

#include <stdint.h>

// ca_process_fn renders `frames` interleaved `f32` frames into `output` or receives them in `input`.
typedef void (*ca_process_fn)(void *user, void *output, void *input, int32_t frames);
// ca_notify_fn receives a `CA_EVENT_*` of a stream.
typedef void (*ca_notify_fn)(void *user, int32_t event);

#define CA_EVENT_REROUTED 1
#define CA_EVENT_ERROR 2

struct CADeviceInfo {
	uint32_t id;
	int32_t is_default;
	int32_t channels;
	int32_t sample_rate;
	int32_t sample_rate_min;
	int32_t sample_rate_max;
	char name[256];
};

struct CAStreamInfo {
	int32_t channels;
	int32_t sample_rate;
	int32_t period_frames;
	int32_t periods;
	char name[256];
	char error[256];
};

int32_t ca_device_count(int32_t is_capture);
int32_t ca_device_info(int32_t is_capture, int32_t index, struct CADeviceInfo *info);
void *ca_open(int32_t is_capture, uint32_t device_id, int32_t channels, int32_t sample_rate, int32_t period_frames,
	int32_t period_ms, int32_t periods, ca_process_fn process, ca_notify_fn notify, void *user,
	struct CAStreamInfo *info);
int32_t ca_start(void *stream);
int32_t ca_stop(void *stream);
void ca_close(void *stream);

#endif
