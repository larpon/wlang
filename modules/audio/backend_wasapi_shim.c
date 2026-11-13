// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// WASAPI streams of `backend_wasapi.w`.
// Shims load ole32 at run time and define GUID to only link with kernel32.

#define COBJMACROS
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <mmreg.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <propsys.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "backend_wasapi_shim.h"

static const GUID w_clsid_mm_device_enumerator = {0xBCDE0395, 0xE52F, 0x467C, {0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E}};
static const GUID w_iid_mm_device_enumerator = {0xA95664D2, 0x9614, 0x4F35, {0xA7, 0x46, 0xDE, 0x8D, 0xB6, 0x36, 0x17, 0xE6}};
static const GUID w_iid_audio_client = {0x1CB9AD4C, 0xDBFA, 0x4C32, {0xB1, 0x78, 0xC2, 0xF5, 0x68, 0xA7, 0x03, 0xB2}};
static const GUID w_iid_audio_render_client = {0xF294ACFC, 0x3146, 0x4483, {0xA7, 0xBF, 0xAD, 0xDC, 0xA7, 0xC2, 0x60, 0xE2}};
static const GUID w_iid_audio_capture_client = {0xC8ADBD64, 0xE71E, 0x48A0, {0xA4, 0xDE, 0x18, 0x5C, 0x39, 0x5C, 0xD3, 0x17}};
static const GUID w_subtype_pcm = {0x00000001, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71}};
static const GUID w_subtype_float = {0x00000003, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71}};
static const PROPERTYKEY w_pkey_friendly_name = {{0xA45C254E, 0xDF1C, 0x4EFD, {0x80, 0x20, 0x67, 0xD1, 0x46, 0xA8, 0x50, 0xE0}}, 14};

typedef HRESULT (WINAPI *w_co_initialize_ex_fn)(LPVOID, DWORD);
typedef void (WINAPI *w_co_uninitialize_fn)(void);
typedef HRESULT (WINAPI *w_co_create_instance_fn)(REFCLSID, LPUNKNOWN, DWORD, REFIID, LPVOID *);
typedef void (WINAPI *w_co_task_mem_free_fn)(LPVOID);

static w_co_initialize_ex_fn w_co_initialize_ex;
static w_co_uninitialize_fn w_co_uninitialize;
static w_co_create_instance_fn w_co_create_instance;
static w_co_task_mem_free_fn w_co_task_mem_free;
static __thread int w_wasapi_thread_has_com;

enum { w_dir_playback = 0, w_dir_capture = 1, w_dir_loopback = 2 };
enum { w_fmt_unknown = 0, w_fmt_u8 = 1, w_fmt_s16 = 2, w_fmt_s24 = 3, w_fmt_s32 = 4, w_fmt_f32 = 5 };

typedef struct WasapiContext {
	IMMDeviceEnumerator *enumerator;
	int must_uninit_com;
} WasapiContext;

typedef struct WasapiStream {
	IAudioClient *client;
	IAudioRenderClient *render;
	IAudioCaptureClient *capture;
	HANDLE event;
	volatile LONG is_stop_requested;
	int is_exclusive;
	UINT32 buffer_frames;
	int frame_bytes;
	DWORD wait_ms;
	unsigned char *staging;
	UINT32 staging_cap;
	UINT32 staging_frames;
	UINT32 staging_pos;
} WasapiStream;

static void w_set_err(char *err, int err_cap, const char *what, HRESULT hr) {
	if (err != NULL && err_cap > 0) {
		snprintf(err, (size_t)err_cap, "%s failed (0x%08lx)", what, (unsigned long)hr);
	}
}

static int w_load_ole32(void) {
	if (w_co_create_instance != NULL) {
		return 1;
	}
	HMODULE ole32 = LoadLibraryW(L"ole32.dll");
	if (ole32 == NULL) {
		return 0;
	}
	w_co_initialize_ex = (w_co_initialize_ex_fn)(void *)GetProcAddress(ole32, "CoInitializeEx");
	w_co_uninitialize = (w_co_uninitialize_fn)(void *)GetProcAddress(ole32, "CoUninitialize");
	w_co_task_mem_free = (w_co_task_mem_free_fn)(void *)GetProcAddress(ole32, "CoTaskMemFree");
	w_co_create_instance = (w_co_create_instance_fn)(void *)GetProcAddress(ole32, "CoCreateInstance");
	return w_co_initialize_ex != NULL && w_co_uninitialize != NULL && w_co_task_mem_free != NULL &&
		w_co_create_instance != NULL;
}

// w_ensure_thread_com initializes COM once on the calling thread.
// NOTE: device thread != init thread
static void w_ensure_thread_com(void) {
	if (!w_wasapi_thread_has_com) {
		w_co_initialize_ex(NULL, COINIT_MULTITHREADED);
		w_wasapi_thread_has_com = 1;
	}
}

static void w_wide_to_utf8(const WCHAR *src, char *dst, int dst_cap) {
	if (dst_cap <= 0) {
		return;
	}
	dst[0] = 0;
	if (src == NULL) {
		return;
	}
	int n = WideCharToMultiByte(CP_UTF8, 0, src, -1, dst, dst_cap, NULL, NULL);
	if (n <= 0) {
		dst[0] = 0;
	}
	dst[dst_cap - 1] = 0;
}

static int w_format_code(const WAVEFORMATEX *wf, unsigned int *mask) {
	WORD tag = wf->wFormatTag;
	*mask = 0;
	if (tag == WAVE_FORMAT_EXTENSIBLE && wf->cbSize >= 22) {
		const WAVEFORMATEXTENSIBLE *ext = (const WAVEFORMATEXTENSIBLE *)wf;
		*mask = (unsigned int)ext->dwChannelMask;
		if (memcmp(&ext->SubFormat, &w_subtype_float, sizeof(GUID)) == 0) {
			tag = WAVE_FORMAT_IEEE_FLOAT;
		} else if (memcmp(&ext->SubFormat, &w_subtype_pcm, sizeof(GUID)) == 0) {
			tag = WAVE_FORMAT_PCM;
		} else {
			return w_fmt_unknown;
		}
	}
	if (tag == WAVE_FORMAT_IEEE_FLOAT) {
		return wf->wBitsPerSample == 32 ? w_fmt_f32 : w_fmt_unknown;
	}
	if (tag == WAVE_FORMAT_PCM) {
		switch (wf->wBitsPerSample) {
		case 8: return w_fmt_u8;
		case 16: return w_fmt_s16;
		case 24: return w_fmt_s24;
		case 32: return w_fmt_s32;
		}
	}
	return w_fmt_unknown;
}

static DWORD w_default_mask(int channels) {
	switch (channels) {
	case 1: return SPEAKER_FRONT_CENTER;
	case 2: return SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT;
	case 3: return SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT | SPEAKER_FRONT_CENTER;
	case 4: return SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT | SPEAKER_BACK_LEFT | SPEAKER_BACK_RIGHT;
	case 6: return KSAUDIO_SPEAKER_5POINT1;
	case 8: return KSAUDIO_SPEAKER_7POINT1_SURROUND;
	}
	return 0;
}

static void w_make_format(WAVEFORMATEXTENSIBLE *ext, int format, int channels, int sample_rate) {
	int bits = format == w_fmt_u8 ? 8 : format == w_fmt_s16 ? 16 : format == w_fmt_s24 ? 24 : 32;
	memset(ext, 0, sizeof(*ext));
	ext->Format.wFormatTag = WAVE_FORMAT_EXTENSIBLE;
	ext->Format.nChannels = (WORD)channels;
	ext->Format.nSamplesPerSec = (DWORD)sample_rate;
	ext->Format.wBitsPerSample = (WORD)bits;
	ext->Format.nBlockAlign = (WORD)(bits / 8 * channels);
	ext->Format.nAvgBytesPerSec = ext->Format.nBlockAlign * (DWORD)sample_rate;
	ext->Format.cbSize = 22;
	ext->Samples.wValidBitsPerSample = (WORD)bits;
	ext->dwChannelMask = w_default_mask(channels);
	ext->SubFormat = format == w_fmt_f32 ? w_subtype_float : w_subtype_pcm;
}

static void w_device_name(IMMDevice *device, char *name, int name_cap) {
	name[0] = 0;
	IPropertyStore *props = NULL;
	if (FAILED(IMMDevice_OpenPropertyStore(device, STGM_READ, &props))) {
		return;
	}
	PROPVARIANT value;
	memset(&value, 0, sizeof(value));
	if (SUCCEEDED(IPropertyStore_GetValue(props, &w_pkey_friendly_name, &value))) {
		if (value.vt == VT_LPWSTR) {
			w_wide_to_utf8(value.pwszVal, name, name_cap);
			w_co_task_mem_free(value.pwszVal);
		}
	}
	IPropertyStore_Release(props);
}

static void w_mix_info(IMMDevice *device, WAudioStreamInfo *info) {
	IAudioClient *client = NULL;
	if (FAILED(IMMDevice_Activate(device, &w_iid_audio_client, CLSCTX_ALL, NULL, (void **)&client))) {
		return;
	}
	WAVEFORMATEX *mix = NULL;
	if (SUCCEEDED(IAudioClient_GetMixFormat(client, &mix))) {
		info->format = w_format_code(mix, &info->channel_mask);
		info->channels = mix->nChannels;
		info->sample_rate = (int)mix->nSamplesPerSec;
		w_co_task_mem_free(mix);
	}
	IAudioClient_Release(client);
}

void *wasapi_context_init(char *err, int err_cap) {
	if (!w_load_ole32()) {
		w_set_err(err, err_cap, "loading ole32.dll", 0);
		return NULL;
	}
	WasapiContext *ctx = (WasapiContext *)calloc(1, sizeof(WasapiContext));
	HRESULT hr = w_co_initialize_ex(NULL, COINIT_MULTITHREADED);
	ctx->must_uninit_com = hr == S_OK || hr == S_FALSE;
	hr = w_co_create_instance(&w_clsid_mm_device_enumerator, NULL, CLSCTX_ALL, &w_iid_mm_device_enumerator,
		(void **)&ctx->enumerator);
	if (FAILED(hr)) {
		w_set_err(err, err_cap, "CoCreateInstance(MMDeviceEnumerator)", hr);
		if (ctx->must_uninit_com) {
			w_co_uninitialize();
		}
		free(ctx);
		return NULL;
	}
	return ctx;
}

void wasapi_context_uninit(void *ctx_ptr) {
	WasapiContext *ctx = (WasapiContext *)ctx_ptr;
	IMMDeviceEnumerator_Release(ctx->enumerator);
	if (ctx->must_uninit_com) {
		w_co_uninitialize();
	}
	free(ctx);
}

// wasapi_enumerate enumerates devices according to id, default flags and mix format of active device at `index`.
// wasapi_enumerate returns 0 after/past the last device.
int wasapi_enumerate(void *ctx_ptr, int is_capture, int index, char *id, int id_cap, int *is_default, void *info_ptr) {
	WasapiContext *ctx = (WasapiContext *)ctx_ptr;
	WAudioStreamInfo *info = (WAudioStreamInfo *)info_ptr;
	EDataFlow flow = is_capture ? eCapture : eRender;
	w_ensure_thread_com();
	IMMDeviceCollection *collection = NULL;
	if (FAILED(IMMDeviceEnumerator_EnumAudioEndpoints(ctx->enumerator, flow, DEVICE_STATE_ACTIVE, &collection))) {
		return 0;
	}
	UINT count = 0;
	IMMDeviceCollection_GetCount(collection, &count);
	IMMDevice *device = NULL;
	if ((UINT)index >= count || FAILED(IMMDeviceCollection_Item(collection, (UINT)index, &device))) {
		IMMDeviceCollection_Release(collection);
		return 0;
	}
	IMMDeviceCollection_Release(collection);
	LPWSTR wide_id = NULL;
	*is_default = 0;
	if (SUCCEEDED(IMMDevice_GetId(device, &wide_id))) {
		w_wide_to_utf8(wide_id, id, id_cap);
		IMMDevice *default_device = NULL;
		if (SUCCEEDED(IMMDeviceEnumerator_GetDefaultAudioEndpoint(ctx->enumerator, flow, eConsole, &default_device))) {
			LPWSTR default_id = NULL;
			if (SUCCEEDED(IMMDevice_GetId(default_device, &default_id))) {
				*is_default = wcscmp(default_id, wide_id) == 0;
				w_co_task_mem_free(default_id);
			}
			IMMDevice_Release(default_device);
		}
		w_co_task_mem_free(wide_id);
	}
	w_device_name(device, info->name, (int)sizeof(info->name));
	w_mix_info(device, info);
	IMMDevice_Release(device);
	return 1;
}

static HRESULT w_get_device(WasapiContext *ctx, const char *id, int id_len, EDataFlow flow, IMMDevice **device) {
	if (id_len <= 0) {
		return IMMDeviceEnumerator_GetDefaultAudioEndpoint(ctx->enumerator, flow, eConsole, device);
	}
	WCHAR wide_id[512];
	int n = MultiByteToWideChar(CP_UTF8, 0, id, id_len, wide_id, 511);
	wide_id[n > 0 ? n : 0] = 0;
	return IMMDeviceEnumerator_GetDevice(ctx->enumerator, wide_id, device);
}

static void w_stream_free(WasapiStream *s) {
	if (s->render != NULL) {
		IAudioRenderClient_Release(s->render);
	}
	if (s->capture != NULL) {
		IAudioCaptureClient_Release(s->capture);
	}
	if (s->client != NULL) {
		IAudioClient_Release(s->client);
	}
	if (s->event != NULL) {
		CloseHandle(s->event);
	}
	free(s->staging);
	free(s);
}

// w_find_exclusive_format finds an exclusive format of `client` and write it to `fmt`.
// w_find_exclusive_format try requested/wanted format first and returns `1` if a format is found, else `0`.
static int w_find_exclusive_format(IAudioClient *client, WAVEFORMATEXTENSIBLE *fmt, int format, int channels,
	int sample_rate) {
	int candidates[5] = {format, w_fmt_f32, w_fmt_s32, w_fmt_s16, w_fmt_s24};
	for (int i = 0; i < 5; i++) {
		if (candidates[i] == w_fmt_unknown) {
			continue;
		}
		w_make_format(fmt, candidates[i], channels, sample_rate);
		if (IAudioClient_IsFormatSupported(client, AUDCLNT_SHAREMODE_EXCLUSIVE, (WAVEFORMATEX *)fmt, NULL) == S_OK) {
			return 1;
		}
		// 24 bit samples in 32 bit containers
		if (candidates[i] == w_fmt_s32) {
			fmt->Samples.wValidBitsPerSample = 24;
			if (IAudioClient_IsFormatSupported(client, AUDCLNT_SHAREMODE_EXCLUSIVE, (WAVEFORMATEX *)fmt, NULL) == S_OK) {
				return 1;
			}
		}
	}
	return 0;
}

// wasapi_open opens an event driven stream.
// `direction`:
// 0 = play
// 1 = capture
// 2 = capture playback of render device
void *wasapi_open(void *ctx_ptr, const char *id, int id_len, int direction, int is_exclusive, int format, int channels,
	int sample_rate, int period_us, int periods, void *info_ptr, char *err, int err_cap) {
	WasapiContext *ctx = (WasapiContext *)ctx_ptr;
	WAudioStreamInfo *info = (WAudioStreamInfo *)info_ptr;
	w_ensure_thread_com();
	if (direction == w_dir_loopback) {
		is_exclusive = 0;
	}
	IMMDevice *device = NULL;
	HRESULT hr = w_get_device(ctx, id, id_len, direction == w_dir_capture ? eCapture : eRender, &device);
	if (FAILED(hr)) {
		w_set_err(err, err_cap, "IMMDeviceEnumerator::GetDevice", hr);
		return NULL;
	}
	WasapiStream *s = (WasapiStream *)calloc(1, sizeof(WasapiStream));
	s->is_exclusive = is_exclusive;
	w_device_name(device, info->name, (int)sizeof(info->name));
	hr = IMMDevice_Activate(device, &w_iid_audio_client, CLSCTX_ALL, NULL, (void **)&s->client);
	if (FAILED(hr)) {
		w_set_err(err, err_cap, "IMMDevice::Activate", hr);
		IMMDevice_Release(device);
		w_stream_free(s);
		return NULL;
	}
	WAVEFORMATEX *mix = NULL;
	hr = IAudioClient_GetMixFormat(s->client, &mix);
	if (FAILED(hr)) {
		w_set_err(err, err_cap, "IAudioClient::GetMixFormat", hr);
		IMMDevice_Release(device);
		w_stream_free(s);
		return NULL;
	}
	WAVEFORMATEXTENSIBLE fmt;
	memset(&fmt, 0, sizeof(fmt));
	if (is_exclusive) {
		unsigned int mix_mask = 0;
		int wanted_format = format != w_fmt_unknown ? format : w_format_code(mix, &mix_mask);
		int wanted_channels = channels > 0 ? channels : mix->nChannels;
		int wanted_rate = sample_rate > 0 ? sample_rate : (int)mix->nSamplesPerSec;
		if (!w_find_exclusive_format(s->client, &fmt, wanted_format, wanted_channels, wanted_rate)) {
			w_co_task_mem_free(mix);
			w_set_err(err, err_cap, "IAudioClient::IsFormatSupported(exclusive)", AUDCLNT_E_UNSUPPORTED_FORMAT);
			IMMDevice_Release(device);
			w_stream_free(s);
			return NULL;
		}
	} else {
		size_t mix_size = sizeof(WAVEFORMATEX) + mix->cbSize;
		memcpy(&fmt, mix, mix_size < sizeof(fmt) ? mix_size : sizeof(fmt));
	}
	w_co_task_mem_free(mix);
	info->format = w_format_code(&fmt.Format, &info->channel_mask);
	info->channels = fmt.Format.nChannels;
	info->sample_rate = (int)fmt.Format.nSamplesPerSec;
	if (info->format == w_fmt_unknown) {
		w_set_err(err, err_cap, "WASAPI mix format", AUDCLNT_E_UNSUPPORTED_FORMAT);
		IMMDevice_Release(device);
		w_stream_free(s);
		return NULL;
	}
	int period_frames = (int)((long long)info->sample_rate * (period_us > 0 ? period_us : 10000) / 1000000);
	if (period_frames < 1) {
		period_frames = 1;
	}
	if (periods < 1) {
		periods = 3;
	}
	REFERENCE_TIME period_hns = (REFERENCE_TIME)period_frames * 10000000 / info->sample_rate;
	DWORD flags = AUDCLNT_STREAMFLAGS_EVENTCALLBACK;
	if (direction == w_dir_loopback) {
		flags |= AUDCLNT_STREAMFLAGS_LOOPBACK;
	}
	if (is_exclusive) {
		REFERENCE_TIME default_period = 0, min_period = 0;
		IAudioClient_GetDevicePeriod(s->client, &default_period, &min_period);
		if (period_hns < min_period) {
			period_hns = min_period;
		}
		hr = IAudioClient_Initialize(s->client, AUDCLNT_SHAREMODE_EXCLUSIVE, flags, period_hns, period_hns,
			(WAVEFORMATEX *)&fmt, NULL);
		if (hr == AUDCLNT_E_BUFFER_SIZE_NOT_ALIGNED) {
			// the aligned buffer size needs a new client
			UINT32 aligned_frames = 0;
			IAudioClient_GetBufferSize(s->client, &aligned_frames);
			period_hns = (REFERENCE_TIME)(10000000.0 * aligned_frames / info->sample_rate + 0.5);
			IAudioClient_Release(s->client);
			s->client = NULL;
			hr = IMMDevice_Activate(device, &w_iid_audio_client, CLSCTX_ALL, NULL, (void **)&s->client);
			if (SUCCEEDED(hr)) {
				hr = IAudioClient_Initialize(s->client, AUDCLNT_SHAREMODE_EXCLUSIVE, flags, period_hns, period_hns,
					(WAVEFORMATEX *)&fmt, NULL);
			}
		}
	} else {
		hr = IAudioClient_Initialize(s->client, AUDCLNT_SHAREMODE_SHARED, flags, period_hns * periods, 0,
			(WAVEFORMATEX *)&fmt, NULL);
	}
	IMMDevice_Release(device);
	if (FAILED(hr)) {
		w_set_err(err, err_cap, "IAudioClient::Initialize", hr);
		w_stream_free(s);
		return NULL;
	}
	s->event = CreateEventW(NULL, FALSE, FALSE, NULL);
	// loopback streams before Windows 10 get no events, the waits time out and poll
	IAudioClient_SetEventHandle(s->client, s->event);
	IAudioClient_GetBufferSize(s->client, &s->buffer_frames);
	s->frame_bytes = fmt.Format.nBlockAlign;
	if (direction == w_dir_playback) {
		hr = IAudioClient_GetService(s->client, &w_iid_audio_render_client, (void **)&s->render);
	} else {
		hr = IAudioClient_GetService(s->client, &w_iid_audio_capture_client, (void **)&s->capture);
		s->staging_cap = s->buffer_frames;
		s->staging = (unsigned char *)malloc((size_t)s->staging_cap * (size_t)s->frame_bytes);
	}
	if (FAILED(hr)) {
		w_set_err(err, err_cap, "IAudioClient::GetService", hr);
		w_stream_free(s);
		return NULL;
	}
	if (is_exclusive) {
		info->period_frames = (int)s->buffer_frames;
		info->periods = 2;
	} else {
		info->period_frames = period_frames;
		info->periods = (int)s->buffer_frames / period_frames > 0 ? (int)s->buffer_frames / period_frames : 1;
	}
	s->wait_ms = (DWORD)(2000 * (long long)info->period_frames / info->sample_rate);
	if (s->wait_ms < 10) {
		s->wait_ms = 10;
	}
	return s;
}

void wasapi_close(void *stream) {
	WasapiStream *s = (WasapiStream *)stream;
	IAudioClient_Stop(s->client);
	w_stream_free(s);
}

// wasapi_start starts the stream.
// NOTE: playback streams in exclusive mode get one buffer of silence
int wasapi_start(void *stream) {
	WasapiStream *s = (WasapiStream *)stream;
	InterlockedExchange(&s->is_stop_requested, 0);
	IAudioClient_Reset(s->client);
	s->staging_frames = 0;
	s->staging_pos = 0;
	if (s->render != NULL && s->is_exclusive) {
		BYTE *data = NULL;
		if (SUCCEEDED(IAudioRenderClient_GetBuffer(s->render, s->buffer_frames, &data))) {
			IAudioRenderClient_ReleaseBuffer(s->render, s->buffer_frames, AUDCLNT_BUFFERFLAGS_SILENT);
		}
	}
	return (int)IAudioClient_Start(s->client);
}

// wasapi_stop stops `stream` and then wake up any blocked `wasapi_write` or `wasapi_read`.
void wasapi_stop(void *stream) {
	WasapiStream *s = (WasapiStream *)stream;
	InterlockedExchange(&s->is_stop_requested, 1);
	SetEvent(s->event);
	IAudioClient_Stop(s->client);
}

// wasapi_write writes `frames` frames to `stream` available buffer space.
// wasapi_write returns the amount of frames written, or -1 on error.
int wasapi_write(void *stream, const void *src, int frames) {
	WasapiStream *s = (WasapiStream *)stream;
	w_ensure_thread_com();
	int done = 0;
	while (done < frames) {
		if (s->is_stop_requested) {
			return done;
		}
		UINT32 available = 0;
		if (s->is_exclusive) {
			// all events of an exclusive stream free whole buffer
			if (WaitForSingleObject(s->event, s->wait_ms) != WAIT_OBJECT_0 || s->is_stop_requested) {
				continue;
			}
			available = s->buffer_frames;
		} else {
			UINT32 padding = 0;
			HRESULT hr = IAudioClient_GetCurrentPadding(s->client, &padding);
			if (FAILED(hr)) {
				return -1;
			}
			available = s->buffer_frames - padding;
			if (available == 0) {
				WaitForSingleObject(s->event, s->wait_ms);
				continue;
			}
		}
		UINT32 n = (UINT32)(frames - done) < available ? (UINT32)(frames - done) : available;
		BYTE *data = NULL;
		if (FAILED(IAudioRenderClient_GetBuffer(s->render, n, &data))) {
			return -1;
		}
		memcpy(data, (const unsigned char *)src + (size_t)done * (size_t)s->frame_bytes, (size_t)n * (size_t)s->frame_bytes);
		IAudioRenderClient_ReleaseBuffer(s->render, n, 0);
		done += (int)n;
	}
	return done;
}

// wasapi_read reads at most `frames` frames after a packet arrives. It returns frames read, or -1 on error.
int wasapi_read(void *stream, void *dst, int frames) {
	WasapiStream *s = (WasapiStream *)stream;
	w_ensure_thread_com();
	for (;;) {
		if (s->is_stop_requested) {
			return 0;
		}
		if (s->staging_pos < s->staging_frames) {
			UINT32 left = s->staging_frames - s->staging_pos;
			UINT32 n = (UINT32)frames < left ? (UINT32)frames : left;
			memcpy(dst, s->staging + (size_t)s->staging_pos * (size_t)s->frame_bytes, (size_t)n * (size_t)s->frame_bytes);
			s->staging_pos += n;
			return (int)n;
		}
		UINT32 packet = 0;
		if (FAILED(IAudioCaptureClient_GetNextPacketSize(s->capture, &packet))) {
			return -1;
		}
		if (packet == 0) {
			WaitForSingleObject(s->event, s->wait_ms);
			continue;
		}
		BYTE *data = NULL;
		UINT32 got = 0;
		DWORD flags = 0;
		HRESULT hr = IAudioCaptureClient_GetBuffer(s->capture, &data, &got, &flags, NULL, NULL);
		if (hr == AUDCLNT_S_BUFFER_EMPTY) {
			continue;
		}
		if (FAILED(hr)) {
			return -1;
		}
		// packets are completely released but the frames wait in `staging` for the next read(s)
		if (got > s->staging_cap) {
			unsigned char *grown = (unsigned char *)realloc(s->staging, (size_t)got * (size_t)s->frame_bytes);
			if (grown == NULL) {
				IAudioCaptureClient_ReleaseBuffer(s->capture, got);
				return -1;
			}
			s->staging = grown;
			s->staging_cap = got;
		}
		if (flags & AUDCLNT_BUFFERFLAGS_SILENT) {
			memset(s->staging, 0, (size_t)got * (size_t)s->frame_bytes);
		} else {
			memcpy(s->staging, data, (size_t)got * (size_t)s->frame_bytes);
		}
		IAudioCaptureClient_ReleaseBuffer(s->capture, got);
		s->staging_frames = got;
		s->staging_pos = 0;
	}
}
