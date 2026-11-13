// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// DirectSound streams of `backend_dsound.w`. Streams poll cursors of looping buffers.
// Loads dsound.dll and user32.dll at run time.

#define COBJMACROS
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <mmreg.h>
#include <dsound.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "backend_dsound_shim.h"

static const GUID ds_subtype_pcm = {0x00000001, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71}};
static const GUID ds_subtype_float = {0x00000003, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71}};

typedef HRESULT (WINAPI *ds_create_fn)(LPCGUID, LPDIRECTSOUND *, LPUNKNOWN);
typedef HRESULT (WINAPI *ds_enumerate_fn)(LPDSENUMCALLBACKW, LPVOID);
typedef HRESULT (WINAPI *ds_capture_create_fn)(LPCGUID, LPDIRECTSOUNDCAPTURE *, LPUNKNOWN);
typedef HWND (WINAPI *ds_window_fn)(void);

static ds_create_fn ds_create;
static ds_enumerate_fn ds_enumerate;
static ds_capture_create_fn ds_capture_create;
static ds_enumerate_fn ds_capture_enumerate;
static ds_window_fn ds_foreground_window;
static ds_window_fn ds_desktop_window;

enum { ds_fmt_unknown = 0, ds_fmt_u8 = 1, ds_fmt_s16 = 2, ds_fmt_s24 = 3, ds_fmt_s32 = 4, ds_fmt_f32 = 5 };

typedef struct DSoundStream {
	IDirectSound *sound;
	IDirectSoundBuffer *buffer;
	IDirectSoundCapture *capture;
	IDirectSoundCaptureBuffer *capture_buffer;
	volatile LONG is_stop_requested;
	DWORD buffer_bytes;
	DWORD period_bytes;
	int frame_bytes;
	int is_u8;
	DWORD cursor;
	DWORD last_play_cursor;
	ULONGLONG written_bytes;
	ULONGLONG played_bytes;
	DWORD sleep_ms;
} DSoundStream;

typedef struct DSoundEnumState {
	int index;
	int found;
	char *id;
	int id_cap;
	int *is_default;
	WAudioStreamInfo *info;
	GUID guid;
	int has_guid;
} DSoundEnumState;

static void ds_set_err(char *err, int err_cap, const char *what, HRESULT hr) {
	if (err != NULL && err_cap > 0) {
		snprintf(err, (size_t)err_cap, "%s failed (0x%08lx)", what, (unsigned long)hr);
	}
}

// dsound_load loads dsound.dll.
// dsound_load returns 0 if dll or fns are missing.
int dsound_load(void) {
	if (ds_create != NULL) {
		return 1;
	}
	HMODULE user32 = LoadLibraryW(L"user32.dll");
	if (user32 != NULL) {
		ds_foreground_window = (ds_window_fn)(void *)GetProcAddress(user32, "GetForegroundWindow");
		ds_desktop_window = (ds_window_fn)(void *)GetProcAddress(user32, "GetDesktopWindow");
	}
	HMODULE dsound = LoadLibraryW(L"dsound.dll");
	if (dsound == NULL) {
		return 0;
	}
	ds_enumerate = (ds_enumerate_fn)(void *)GetProcAddress(dsound, "DirectSoundEnumerateW");
	ds_capture_create = (ds_capture_create_fn)(void *)GetProcAddress(dsound, "DirectSoundCaptureCreate");
	ds_capture_enumerate = (ds_enumerate_fn)(void *)GetProcAddress(dsound, "DirectSoundCaptureEnumerateW");
	ds_create = (ds_create_fn)(void *)GetProcAddress(dsound, "DirectSoundCreate");
	return ds_create != NULL && ds_enumerate != NULL && ds_capture_create != NULL && ds_capture_enumerate != NULL;
}

static BOOL CALLBACK ds_enum_callback(LPGUID guid, LPCWSTR description, LPCWSTR module, LPVOID user) {
	(void)module;
	DSoundEnumState *state = (DSoundEnumState *)user;
	if (state->index-- != 0) {
		return TRUE;
	}
	state->found = 1;
	*state->is_default = guid == NULL;
	state->id[0] = 0;
	if (guid != NULL) {
		snprintf(state->id, (size_t)state->id_cap, "{%08lX-%04X-%04X-%02X%02X-%02X%02X%02X%02X%02X%02X}",
			(unsigned long)guid->Data1, guid->Data2, guid->Data3, guid->Data4[0], guid->Data4[1], guid->Data4[2],
			guid->Data4[3], guid->Data4[4], guid->Data4[5], guid->Data4[6], guid->Data4[7]);
	}
	state->info->name[0] = 0;
	WideCharToMultiByte(CP_UTF8, 0, description, -1, state->info->name, (int)sizeof(state->info->name), NULL, NULL);
	state->info->name[sizeof(state->info->name) - 1] = 0;
	return FALSE;
}

// dsound_enumerate enumerates devices so they are unique.
int dsound_enumerate(int is_capture, int index, char *id, int id_cap, int *is_default, void *info) {
	DSoundEnumState state;
	memset(&state, 0, sizeof(state));
	state.index = index;
	state.id = id;
	state.id_cap = id_cap;
	state.is_default = is_default;
	state.info = (WAudioStreamInfo *)info;
	if (is_capture) {
		ds_capture_enumerate(ds_enum_callback, &state);
	} else {
		ds_enumerate(ds_enum_callback, &state);
	}
	return state.found;
}

static int ds_parse_guid(const char *id, int id_len, GUID *guid) {
	char text[64];
	if (id_len <= 0 || id_len >= (int)sizeof(text)) {
		return 0;
	}
	memcpy(text, id, (size_t)id_len);
	text[id_len] = 0;
	unsigned long data1 = 0;
	unsigned int data2 = 0, data3 = 0, data4[8];
	if (sscanf(text, "{%8lx-%4x-%4x-%2x%2x-%2x%2x%2x%2x%2x%2x}", &data1, &data2, &data3, &data4[0], &data4[1],
			&data4[2], &data4[3], &data4[4], &data4[5], &data4[6], &data4[7]) != 11) {
		return 0;
	}
	guid->Data1 = (DWORD)data1;
	guid->Data2 = (WORD)data2;
	guid->Data3 = (WORD)data3;
	for (int i = 0; i < 8; i++) {
		guid->Data4[i] = (BYTE)data4[i];
	}
	return 1;
}

static void ds_make_format(WAVEFORMATEXTENSIBLE *ext, int format, int channels, int sample_rate) {
	int bits = format == ds_fmt_u8 ? 8 : format == ds_fmt_s16 ? 16 : format == ds_fmt_s24 ? 24 : 32;
	memset(ext, 0, sizeof(*ext));
	ext->Format.nChannels = (WORD)channels;
	ext->Format.nSamplesPerSec = (DWORD)sample_rate;
	ext->Format.wBitsPerSample = (WORD)bits;
	ext->Format.nBlockAlign = (WORD)(bits / 8 * channels);
	ext->Format.nAvgBytesPerSec = ext->Format.nBlockAlign * (DWORD)sample_rate;
	if (channels <= 2 && bits <= 16) {
		ext->Format.wFormatTag = WAVE_FORMAT_PCM;
		return;
	}
	ext->Format.wFormatTag = WAVE_FORMAT_EXTENSIBLE;
	ext->Format.cbSize = 22;
	ext->Samples.wValidBitsPerSample = (WORD)bits;
	ext->SubFormat = format == ds_fmt_f32 ? ds_subtype_float : ds_subtype_pcm;
}

static void ds_stream_free(DSoundStream *s) {
	if (s->buffer != NULL) {
		IDirectSoundBuffer_Release(s->buffer);
	}
	if (s->sound != NULL) {
		IDirectSound_Release(s->sound);
	}
	if (s->capture_buffer != NULL) {
		IDirectSoundCaptureBuffer_Release(s->capture_buffer);
	}
	if (s->capture != NULL) {
		IDirectSoundCapture_Release(s->capture);
	}
	free(s);
}

static HRESULT ds_create_buffer(DSoundStream *s, int is_capture, WAVEFORMATEXTENSIBLE *fmt) {
	if (is_capture) {
		DSCBUFFERDESC desc;
		memset(&desc, 0, sizeof(desc));
		desc.dwSize = sizeof(desc);
		desc.dwBufferBytes = s->buffer_bytes;
		desc.lpwfxFormat = (WAVEFORMATEX *)fmt;
		return IDirectSoundCapture_CreateCaptureBuffer(s->capture, &desc, &s->capture_buffer, NULL);
	}
	DSBUFFERDESC desc;
	memset(&desc, 0, sizeof(desc));
	desc.dwSize = sizeof(desc);
	desc.dwFlags = DSBCAPS_GLOBALFOCUS | DSBCAPS_GETCURRENTPOSITION2;
	desc.dwBufferBytes = s->buffer_bytes;
	desc.lpwfxFormat = (WAVEFORMATEX *)fmt;
	return IDirectSound_CreateSoundBuffer(s->sound, &desc, &s->buffer, NULL);
}

// dsound_open opens a looping secondary or capture buffer of `periods` periods. Unknown format become `s16`.
void *dsound_open(const char *id, int id_len, int is_capture, int format, int channels, int sample_rate,
	int period_us, int periods, void *info_ptr, char *err, int err_cap) {
	WAudioStreamInfo *info = (WAudioStreamInfo *)info_ptr;
	GUID guid;
	int has_guid = ds_parse_guid(id, id_len, &guid);
	if (id_len > 0 && !has_guid) {
		ds_set_err(err, err_cap, "parsing the device id", E_INVALIDARG);
		return NULL;
	}
	DSoundStream *s = (DSoundStream *)calloc(1, sizeof(DSoundStream));
	HRESULT hr;
	if (is_capture) {
		hr = ds_capture_create(has_guid ? &guid : NULL, &s->capture, NULL);
	} else {
		hr = ds_create(has_guid ? &guid : NULL, &s->sound, NULL);
		if (SUCCEEDED(hr)) {
			HWND window = ds_foreground_window != NULL ? ds_foreground_window() : NULL;
			if (window == NULL && ds_desktop_window != NULL) {
				window = ds_desktop_window();
			}
			hr = IDirectSound_SetCooperativeLevel(s->sound, window, DSSCL_PRIORITY);
		}
	}
	if (FAILED(hr)) {
		ds_set_err(err, err_cap, is_capture ? "DirectSoundCaptureCreate" : "DirectSoundCreate", hr);
		ds_stream_free(s);
		return NULL;
	}
	if (format == ds_fmt_unknown) {
		format = ds_fmt_s16;
	}
	channels = channels > 0 ? channels : 2;
	sample_rate = sample_rate > 0 ? sample_rate : 48000;
	int period_frames = (int)((long long)sample_rate * (period_us > 0 ? period_us : 10000) / 1000000);
	if (period_frames < 1) {
		period_frames = 1;
	}
	if (periods < 2) {
		periods = 2;
	}
	WAVEFORMATEXTENSIBLE fmt;
	for (int attempt = 0; attempt < 2; attempt++) {
		ds_make_format(&fmt, format, channels, sample_rate);
		s->frame_bytes = fmt.Format.nBlockAlign;
		s->period_bytes = (DWORD)period_frames * (DWORD)s->frame_bytes;
		s->buffer_bytes = s->period_bytes * (DWORD)periods;
		hr = ds_create_buffer(s, is_capture, &fmt);
		if (SUCCEEDED(hr) || format == ds_fmt_s16) {
			break;
		}
		// not all drivers take float or wide formats
		format = ds_fmt_s16;
	}
	if (FAILED(hr)) {
		ds_set_err(err, err_cap, is_capture ? "IDirectSoundCapture::CreateCaptureBuffer" :
			"IDirectSound::CreateSoundBuffer", hr);
		ds_stream_free(s);
		return NULL;
	}
	s->is_u8 = format == ds_fmt_u8;
	s->sleep_ms = (DWORD)(1000 * (long long)period_frames / sample_rate / 4);
	if (s->sleep_ms < 1) {
		s->sleep_ms = 1;
	}
	info->format = format;
	info->channels = channels;
	info->sample_rate = sample_rate;
	info->channel_mask = 0;
	info->period_frames = period_frames;
	info->periods = periods;
	char found_id[128];
	int is_default = 0;
	WAudioStreamInfo found;
	for (int i = 0; dsound_enumerate(is_capture, i, found_id, (int)sizeof(found_id), &is_default, &found); i++) {
		if ((int)strlen(found_id) == id_len && _strnicmp(found_id, id, (size_t)id_len) == 0) {
			memcpy(info->name, found.name, sizeof(info->name));
			break;
		}
	}
	return s;
}

void dsound_close(void *stream) {
	DSoundStream *s = (DSoundStream *)stream;
	dsound_stop(stream);
	ds_stream_free(s);
}

// dsound_start starts the buffer loop after it fills a playback buffer with silence.
int dsound_start(void *stream) {
	DSoundStream *s = (DSoundStream *)stream;
	InterlockedExchange(&s->is_stop_requested, 0);
	s->cursor = 0;
	s->last_play_cursor = 0;
	s->written_bytes = 0;
	s->played_bytes = 0;
	if (s->capture_buffer != NULL) {
		DWORD capture_cursor = 0, read_cursor = 0;
		HRESULT hr = IDirectSoundCaptureBuffer_Start(s->capture_buffer, DSCBSTART_LOOPING);
		IDirectSoundCaptureBuffer_GetCurrentPosition(s->capture_buffer, &capture_cursor, &read_cursor);
		s->cursor = read_cursor;
		return (int)hr;
	}
	void *part1 = NULL, *part2 = NULL;
	DWORD size1 = 0, size2 = 0;
	if (SUCCEEDED(IDirectSoundBuffer_Lock(s->buffer, 0, s->buffer_bytes, &part1, &size1, &part2, &size2, 0))) {
		memset(part1, s->is_u8 ? 0x80 : 0, size1);
		if (part2 != NULL) {
			memset(part2, s->is_u8 ? 0x80 : 0, size2);
		}
		IDirectSoundBuffer_Unlock(s->buffer, part1, size1, part2, size2);
	}
	IDirectSoundBuffer_SetCurrentPosition(s->buffer, 0);
	return (int)IDirectSoundBuffer_Play(s->buffer, 0, 0, DSBPLAY_LOOPING);
}

// dsound_stop stops buffer and wakes a polling `dsound_write` or `dsound_read`.
void dsound_stop(void *stream) {
	DSoundStream *s = (DSoundStream *)stream;
	InterlockedExchange(&s->is_stop_requested, 1);
	if (s->buffer != NULL) {
		IDirectSoundBuffer_Stop(s->buffer);
	}
	if (s->capture_buffer != NULL) {
		IDirectSoundCaptureBuffer_Stop(s->capture_buffer);
	}
}

static void ds_copy_in(DSoundStream *s, const unsigned char *src, DWORD bytes) {
	void *part1 = NULL, *part2 = NULL;
	DWORD size1 = 0, size2 = 0;
	if (FAILED(IDirectSoundBuffer_Lock(s->buffer, s->cursor, bytes, &part1, &size1, &part2, &size2, 0))) {
		return;
	}
	memcpy(part1, src, size1);
	if (part2 != NULL) {
		memcpy(part2, src + size1, size2);
	}
	IDirectSoundBuffer_Unlock(s->buffer, part1, size1, part2, size2);
}

// dsound_write writes `frames` frames ahead of the play cursor. It returns frames written, or -1 on error.
int dsound_write(void *stream, const void *src, int frames) {
	DSoundStream *s = (DSoundStream *)stream;
	DWORD total = (DWORD)frames * (DWORD)s->frame_bytes;
	DWORD done = 0;
	while (done < total) {
		if (s->is_stop_requested) {
			return (int)(done / (DWORD)s->frame_bytes);
		}
		DWORD play_cursor = 0, write_cursor = 0;
		if (FAILED(IDirectSoundBuffer_GetCurrentPosition(s->buffer, &play_cursor, &write_cursor))) {
			return -1;
		}
		s->played_bytes += (play_cursor + s->buffer_bytes - s->last_play_cursor) % s->buffer_bytes;
		s->last_play_cursor = play_cursor;
		// bytes between the play and the write cursor is committed. Any underruns will restart at the write cursor
		DWORD lead = (write_cursor + s->buffer_bytes - play_cursor) % s->buffer_bytes;
		if (s->written_bytes < s->played_bytes + lead) {
			s->written_bytes = s->played_bytes + lead;
			s->cursor = write_cursor;
		}
		DWORD queued = (DWORD)(s->written_bytes - s->played_bytes);
		DWORD space = queued < s->buffer_bytes ? s->buffer_bytes - queued : 0;
		space -= space % (DWORD)s->frame_bytes;
		DWORD wanted = total - done < s->period_bytes ? total - done : s->period_bytes;
		if (space < wanted) {
			Sleep(s->sleep_ms);
			continue;
		}
		DWORD n = total - done < space ? total - done : space;
		ds_copy_in(s, (const unsigned char *)src + done, n);
		s->cursor = (s->cursor + n) % s->buffer_bytes;
		s->written_bytes += n;
		done += n;
	}
	return frames;
}

// dsound_read reads `frames` frames after the read cursor passes them.
// dsound_read returns frames read, or -1 on error.
int dsound_read(void *stream, void *dst, int frames) {
	DSoundStream *s = (DSoundStream *)stream;
	DWORD total = (DWORD)frames * (DWORD)s->frame_bytes;
	for (;;) {
		if (s->is_stop_requested) {
			return 0;
		}
		DWORD capture_cursor = 0, read_cursor = 0;
		if (FAILED(IDirectSoundCaptureBuffer_GetCurrentPosition(s->capture_buffer, &capture_cursor, &read_cursor))) {
			return -1;
		}
		DWORD available = (read_cursor + s->buffer_bytes - s->cursor) % s->buffer_bytes;
		if (available < total) {
			Sleep(s->sleep_ms);
			continue;
		}
		void *part1 = NULL, *part2 = NULL;
		DWORD size1 = 0, size2 = 0;
		if (FAILED(IDirectSoundCaptureBuffer_Lock(s->capture_buffer, s->cursor, total, &part1, &size1, &part2, &size2,
				0))) {
			return -1;
		}
		memcpy(dst, part1, size1);
		if (part2 != NULL) {
			memcpy((unsigned char *)dst + size1, part2, size2);
		}
		IDirectSoundCaptureBuffer_Unlock(s->capture_buffer, part1, size1, part2, size2);
		s->cursor = (s->cursor + total) % s->buffer_bytes;
		return frames;
	}
}
