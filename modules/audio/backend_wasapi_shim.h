// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Header decls for `backend_wasapi_shim.c`

#ifndef W_AUDIO_BACKEND_WASAPI_SHIM_H
#define W_AUDIO_BACKEND_WASAPI_SHIM_H

#ifndef W_AUDIO_STREAM_INFO
#define W_AUDIO_STREAM_INFO

// WAudioStreamInfo has the layout of `WinStreamInfo` of `backend_wasapi.w`. `format` is `audio.Format`.
typedef struct WAudioStreamInfo {
	int format;
	int channels;
	int sample_rate;
	unsigned int channel_mask;
	int period_frames;
	int periods;
	char name[256];
} WAudioStreamInfo;
#endif

void *wasapi_context_init(char *err, int err_cap);
void wasapi_context_uninit(void *ctx);
int wasapi_enumerate(void *ctx, int is_capture, int index, char *id, int id_cap, int *is_default, void *info);
void *wasapi_open(void *ctx, const char *id, int id_len, int direction, int is_exclusive, int format, int channels,
	int sample_rate, int period_us, int periods, void *info, char *err, int err_cap);
void wasapi_close(void *stream);
int wasapi_start(void *stream);
void wasapi_stop(void *stream);
int wasapi_write(void *stream, const void *src, int frames);
int wasapi_read(void *stream, void *dst, int frames);

#endif
