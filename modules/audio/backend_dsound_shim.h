// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Header decls for `backend_dsound_shim.c`

#ifndef W_AUDIO_BACKEND_DSOUND_SHIM_H
#define W_AUDIO_BACKEND_DSOUND_SHIM_H

#ifndef W_AUDIO_STREAM_INFO
#define W_AUDIO_STREAM_INFO
// WAudioStreamInfo has the layout of `WinStreamInfo` of `backend_wasapi.w`.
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

int dsound_load(void);
int dsound_enumerate(int is_capture, int index, char *id, int id_cap, int *is_default, void *info);
void *dsound_open(const char *id, int id_len, int is_capture, int format, int channels, int sample_rate,
	int period_us, int periods, void *info, char *err, int err_cap);
void dsound_close(void *stream);
int dsound_start(void *stream);
void dsound_stop(void *stream);
int dsound_write(void *stream, const void *src, int frames);
int dsound_read(void *stream, void *dst, int frames);

#endif
