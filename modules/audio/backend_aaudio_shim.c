// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// AAudio streams of the `audio` module. The shim loads `libaaudio.so` of Android 8+ at run time, so a program runs on
// older Android versions with the OpenSL ES backend. File declares the AAudio types and constants, so an NDK header is not necessary.

#include "backend_aaudio_shim.h"

#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct AAudioStreamBuilderStruct AAudioStreamBuilder;
typedef struct AAudioStreamStruct AAudioStream;
typedef int32_t aaudio_result_t;

#define AAUDIO_OK 0
#define AAUDIO_ERROR_DISCONNECTED (-899)
#define AAUDIO_UNSPECIFIED 0
#define AAUDIO_DIRECTION_OUTPUT 0
#define AAUDIO_DIRECTION_INPUT 1
#define AAUDIO_FORMAT_PCM_I16 1
#define AAUDIO_FORMAT_PCM_FLOAT 2
#define AAUDIO_FORMAT_PCM_I24_PACKED 3
#define AAUDIO_FORMAT_PCM_I32 4
#define AAUDIO_SHARING_MODE_EXCLUSIVE 0
#define AAUDIO_SHARING_MODE_SHARED 1
#define AAUDIO_PERFORMANCE_MODE_NONE 10
#define AAUDIO_PERFORMANCE_MODE_LOW_LATENCY 12
#define AAUDIO_CALLBACK_RESULT_CONTINUE 0
#define AAUDIO_STREAM_STATE_STOPPED 10

typedef int32_t (*aa_data_callback)(AAudioStream *stream, void *user, void *data, int32_t frames);
typedef void (*aa_error_callback)(AAudioStream *stream, void *user, aaudio_result_t error);

static struct {
	void *lib;
	int refs;
	aaudio_result_t (*create_builder)(AAudioStreamBuilder **builder);
	void (*set_device_id)(AAudioStreamBuilder *builder, int32_t device_id);
	void (*set_direction)(AAudioStreamBuilder *builder, int32_t direction);
	void (*set_sharing_mode)(AAudioStreamBuilder *builder, int32_t mode);
	void (*set_format)(AAudioStreamBuilder *builder, int32_t format);
	void (*set_channel_count)(AAudioStreamBuilder *builder, int32_t channels);
	void (*set_sample_rate)(AAudioStreamBuilder *builder, int32_t rate);
	void (*set_buffer_capacity)(AAudioStreamBuilder *builder, int32_t frames);
	void (*set_frames_per_callback)(AAudioStreamBuilder *builder, int32_t frames);
	void (*set_performance_mode)(AAudioStreamBuilder *builder, int32_t mode);
	void (*set_data_callback)(AAudioStreamBuilder *builder, aa_data_callback callback, void *user);
	void (*set_error_callback)(AAudioStreamBuilder *builder, aa_error_callback callback, void *user);
	aaudio_result_t (*open_stream)(AAudioStreamBuilder *builder, AAudioStream **stream);
	aaudio_result_t (*delete_builder)(AAudioStreamBuilder *builder);
	aaudio_result_t (*close)(AAudioStream *stream);
	aaudio_result_t (*request_start)(AAudioStream *stream);
	aaudio_result_t (*request_stop)(AAudioStream *stream);
	aaudio_result_t (*wait_for_state_change)(AAudioStream *stream, int32_t state, int32_t *next_state,
		int64_t timeout_ns);
	int32_t (*get_sample_rate)(AAudioStream *stream);
	int32_t (*get_channel_count)(AAudioStream *stream);
	int32_t (*get_format)(AAudioStream *stream);
	int32_t (*get_frames_per_burst)(AAudioStream *stream);
	int32_t (*get_buffer_capacity)(AAudioStream *stream);
	aaudio_result_t (*set_buffer_size)(AAudioStream *stream, int32_t frames);
	int32_t (*get_state)(AAudioStream *stream);
	const char *(*convert_result_to_text)(aaudio_result_t result);
} aa;

typedef struct AaStream {
	AAudioStream *stream;
	pthread_mutex_t lock;
	pthread_cond_t rerouted;
	int is_rerouting; // the error callback sets it without the lock
	int is_capture;
	int is_default;
	int is_started;
	int is_closing;
	int format; // `AA_FORMAT_*` of the open stream
	int channels;
	int sample_rate;
	int period_frames;
	int periods;
	int is_exclusive;
	int is_low_latency;
	aa_process_fn process;
	aa_notify_fn notify;
	void *user;
} AaStream;

static void *aa_sym(const char *name) {
	return dlsym(aa.lib, name);
}

int32_t aa_load(void) {
	if (aa.refs > 0) {
		aa.refs++;
		return 1;
	}
	aa.lib = dlopen("libaaudio.so", RTLD_NOW);
	if (aa.lib == NULL) {
		return 0;
	}
	*(void **)&aa.create_builder = aa_sym("AAudio_createStreamBuilder");
	*(void **)&aa.set_device_id = aa_sym("AAudioStreamBuilder_setDeviceId");
	*(void **)&aa.set_direction = aa_sym("AAudioStreamBuilder_setDirection");
	*(void **)&aa.set_sharing_mode = aa_sym("AAudioStreamBuilder_setSharingMode");
	*(void **)&aa.set_format = aa_sym("AAudioStreamBuilder_setFormat");
	*(void **)&aa.set_channel_count = aa_sym("AAudioStreamBuilder_setChannelCount");
	*(void **)&aa.set_sample_rate = aa_sym("AAudioStreamBuilder_setSampleRate");
	*(void **)&aa.set_buffer_capacity = aa_sym("AAudioStreamBuilder_setBufferCapacityInFrames");
	*(void **)&aa.set_frames_per_callback = aa_sym("AAudioStreamBuilder_setFramesPerDataCallback");
	*(void **)&aa.set_performance_mode = aa_sym("AAudioStreamBuilder_setPerformanceMode");
	*(void **)&aa.set_data_callback = aa_sym("AAudioStreamBuilder_setDataCallback");
	*(void **)&aa.set_error_callback = aa_sym("AAudioStreamBuilder_setErrorCallback");
	*(void **)&aa.open_stream = aa_sym("AAudioStreamBuilder_openStream");
	*(void **)&aa.delete_builder = aa_sym("AAudioStreamBuilder_delete");
	*(void **)&aa.close = aa_sym("AAudioStream_close");
	*(void **)&aa.request_start = aa_sym("AAudioStream_requestStart");
	*(void **)&aa.request_stop = aa_sym("AAudioStream_requestStop");
	*(void **)&aa.wait_for_state_change = aa_sym("AAudioStream_waitForStateChange");
	*(void **)&aa.get_sample_rate = aa_sym("AAudioStream_getSampleRate");
	*(void **)&aa.get_channel_count = aa_sym("AAudioStream_getChannelCount");
	*(void **)&aa.get_format = aa_sym("AAudioStream_getFormat");
	*(void **)&aa.get_frames_per_burst = aa_sym("AAudioStream_getFramesPerBurst");
	*(void **)&aa.get_buffer_capacity = aa_sym("AAudioStream_getBufferCapacityInFrames");
	*(void **)&aa.set_buffer_size = aa_sym("AAudioStream_setBufferSizeInFrames");
	*(void **)&aa.get_state = aa_sym("AAudioStream_getState");
	*(void **)&aa.convert_result_to_text = aa_sym("AAudio_convertResultToText");
	if (aa.create_builder == NULL || aa.open_stream == NULL || aa.set_data_callback == NULL ||
		aa.request_start == NULL || aa.request_stop == NULL || aa.close == NULL || aa.delete_builder == NULL) {
		dlclose(aa.lib);
		memset(&aa, 0, sizeof(aa));
		return 0;
	}
	aa.refs = 1;
	return 1;
}

void aa_unload(void) {
	if (aa.refs > 0 && --aa.refs == 0) {
		dlclose(aa.lib);
		memset(&aa, 0, sizeof(aa));
	}
}

const char *aa_result_text(int32_t result) {
	if (aa.convert_result_to_text != NULL) {
		return aa.convert_result_to_text(result);
	}
	return "AAudio error";
}

static int aa_format_of(int format) {
	switch (format) {
	case AA_FORMAT_S16:
		return AAUDIO_FORMAT_PCM_I16;
	case AA_FORMAT_S24:
		return AAUDIO_FORMAT_PCM_I24_PACKED;
	case AA_FORMAT_S32:
		return AAUDIO_FORMAT_PCM_I32;
	case AA_FORMAT_F32:
		return AAUDIO_FORMAT_PCM_FLOAT;
	default:
		return AAUDIO_UNSPECIFIED;
	}
}

static int aa_format_from(int format) {
	switch (format) {
	case AAUDIO_FORMAT_PCM_I16:
		return AA_FORMAT_S16;
	case AAUDIO_FORMAT_PCM_I24_PACKED:
		return AA_FORMAT_S24;
	case AAUDIO_FORMAT_PCM_I32:
		return AA_FORMAT_S32;
	case AAUDIO_FORMAT_PCM_FLOAT:
		return AA_FORMAT_F32;
	default:
		return 0;
	}
}

static int32_t aa_on_data(AAudioStream *stream, void *user, void *data, int32_t frames) {
	AaStream *s = (AaStream *)user;
	(void)stream;
	if (s->is_capture) {
		s->process(s->user, NULL, data, frames);
	} else {
		s->process(s->user, data, NULL, frames);
	}
	return AAUDIO_CALLBACK_RESULT_CONTINUE;
}

static void aa_on_error(AAudioStream *stream, void *user, aaudio_result_t error);

// aa_open_stream opens `s->stream` with the format of `s` and returns the AAudio result. Fields of value `0` pick the
// native values.
static aaudio_result_t aa_open_stream(AaStream *s, int device_id) {
	AAudioStreamBuilder *builder = NULL;
	aaudio_result_t result = aa.create_builder(&builder);
	if (result != AAUDIO_OK) {
		return result;
	}
	if (device_id > 0 && aa.set_device_id != NULL) {
		aa.set_device_id(builder, device_id);
	}
	aa.set_direction(builder, s->is_capture ? AAUDIO_DIRECTION_INPUT : AAUDIO_DIRECTION_OUTPUT);
	aa.set_sharing_mode(builder, s->is_exclusive ? AAUDIO_SHARING_MODE_EXCLUSIVE : AAUDIO_SHARING_MODE_SHARED);
	aa.set_format(builder, aa_format_of(s->format));
	if (s->channels > 0) {
		aa.set_channel_count(builder, s->channels);
	}
	if (s->sample_rate > 0) {
		aa.set_sample_rate(builder, s->sample_rate);
	}
	if (s->period_frames > 0 && aa.set_buffer_capacity != NULL) {
		aa.set_buffer_capacity(builder, s->period_frames * s->periods);
	}
	if (aa.set_performance_mode != NULL) {
		aa.set_performance_mode(builder,
			s->is_low_latency ? AAUDIO_PERFORMANCE_MODE_LOW_LATENCY : AAUDIO_PERFORMANCE_MODE_NONE);
	}
	aa.set_data_callback(builder, aa_on_data, s);
	if (aa.set_error_callback != NULL) {
		aa.set_error_callback(builder, aa_on_error, s);
	}
	result = aa.open_stream(builder, &s->stream);
	aa.delete_builder(builder);
	if (result != AAUDIO_OK) {
		s->stream = NULL;
	}
	return result;
}

// aa_reopen runs on its own thread after a disconnect. Internal callbacks must not close a stream.
static void *aa_reopen(void *arg) {
	AaStream *s = (AaStream *)arg;
	pthread_mutex_lock(&s->lock);
	if (s->is_closing) {
		__atomic_store_n(&s->is_rerouting, 0, __ATOMIC_SEQ_CST);
		pthread_cond_broadcast(&s->rerouted);
		pthread_mutex_unlock(&s->lock);
		return NULL;
	}
	int format = s->format;
	int channels = s->channels;
	int rate = s->sample_rate;
	if (s->stream != NULL) {
		aa.request_stop(s->stream);
		aa.close(s->stream);
		s->stream = NULL;
	}
	// new default device get the format the client was set up for and AAudio then converts
	aaudio_result_t result = aa_open_stream(s, 0);
	int is_same_format = result == AAUDIO_OK && aa_format_from(aa.get_format(s->stream)) == format &&
		aa.get_channel_count(s->stream) == channels && aa.get_sample_rate(s->stream) == rate;
	if (result == AAUDIO_OK && is_same_format && s->is_started) {
		result = aa.request_start(s->stream);
	}
	pthread_mutex_unlock(&s->lock);
	s->notify(s->user, result == AAUDIO_OK && is_same_format ? AA_EVENT_REROUTED : AA_EVENT_ERROR);
	pthread_mutex_lock(&s->lock);
	__atomic_store_n(&s->is_rerouting, 0, __ATOMIC_SEQ_CST);
	pthread_cond_broadcast(&s->rerouted);
	pthread_mutex_unlock(&s->lock);
	return NULL;
}

static void aa_on_error(AAudioStream *stream, void *user, aaudio_result_t error) {
	AaStream *s = (AaStream *)user;
	(void)stream;
	if (error == AAUDIO_ERROR_DISCONNECTED && s->is_default) {
		if (__atomic_exchange_n(&s->is_rerouting, 1, __ATOMIC_SEQ_CST)) {
			return;
		}
		pthread_t thread;
		if (pthread_create(&thread, NULL, aa_reopen, s) == 0) {
			pthread_detach(thread);
			return;
		}
		__atomic_store_n(&s->is_rerouting, 0, __ATOMIC_SEQ_CST);
	}
	s->notify(s->user, AA_EVENT_ERROR);
}

void aa_close(void *stream) {
	AaStream *s = (AaStream *)stream;
	pthread_mutex_lock(&s->lock);
	s->is_closing = 1;
	while (__atomic_load_n(&s->is_rerouting, __ATOMIC_SEQ_CST)) {
		pthread_cond_wait(&s->rerouted, &s->lock);
	}
	pthread_mutex_unlock(&s->lock);
	if (s->stream != NULL) {
		aa.close(s->stream);
	}
	pthread_cond_destroy(&s->rerouted);
	pthread_mutex_destroy(&s->lock);
	free(s);
}

void *aa_open(int32_t is_capture, int32_t device_id, int32_t format, int32_t channels, int32_t sample_rate,
	int32_t period_frames, int32_t period_ms, int32_t periods, int32_t is_exclusive, int32_t is_low_latency,
	aa_process_fn process, aa_notify_fn notify, void *user, struct AAStreamInfo *info) {
	memset(info, 0, sizeof(*info));
	AaStream *s = (AaStream *)calloc(1, sizeof(AaStream));
	if (s == NULL) {
		snprintf(info->error, sizeof(info->error), "out of memory");
		return NULL;
	}
	pthread_mutex_init(&s->lock, NULL);
	pthread_cond_init(&s->rerouted, NULL);
	s->is_capture = is_capture;
	s->is_default = device_id <= 0;
	s->format = format;
	s->channels = channels;
	s->sample_rate = sample_rate;
	s->periods = periods > 0 ? periods : 3;
	s->period_frames = period_frames > 0 ? period_frames :
		(sample_rate > 0 && period_ms > 0 ? sample_rate * period_ms / 1000 : 0);
	s->is_exclusive = is_exclusive;
	s->is_low_latency = is_low_latency;
	s->process = process;
	s->notify = notify;
	s->user = user;
	aaudio_result_t result = aa_open_stream(s, device_id);
	if (result != AAUDIO_OK && s->format != 0) {
		// the requested format may be newer than the device, take the native one
		s->format = 0;
		result = aa_open_stream(s, device_id);
	}
	if (result != AAUDIO_OK) {
		snprintf(info->error, sizeof(info->error), "AAudioStreamBuilder_openStream failed: %s",
			aa_result_text(result));
		pthread_cond_destroy(&s->rerouted);
		pthread_mutex_destroy(&s->lock);
		free(s);
		return NULL;
	}
	s->format = aa_format_from(aa.get_format(s->stream));
	s->channels = aa.get_channel_count(s->stream);
	s->sample_rate = aa.get_sample_rate(s->stream);
	if (s->format == 0) {
		snprintf(info->error, sizeof(info->error), "unsupported AAudio format %d", aa.get_format(s->stream));
		aa.close(s->stream);
		pthread_cond_destroy(&s->rerouted);
		pthread_mutex_destroy(&s->lock);
		free(s);
		return NULL;
	}
	int burst = aa.get_frames_per_burst != NULL ? aa.get_frames_per_burst(s->stream) : 0;
	int capacity = aa.get_buffer_capacity != NULL ? aa.get_buffer_capacity(s->stream) : 0;
	if (s->period_frames < 1) {
		s->period_frames = burst > 0 ? burst : s->sample_rate / 100;
	}
	// a buffer of `periods` bursts, the latency of the device can not be lower
	if (burst > 0 && aa.set_buffer_size != NULL) {
		int buffer_frames = burst * s->periods;
		if (capacity > 0 && buffer_frames > capacity) {
			buffer_frames = capacity;
		}
		aa.set_buffer_size(s->stream, buffer_frames);
	}
	info->format = s->format;
	info->channels = s->channels;
	info->sample_rate = s->sample_rate;
	info->period_frames = burst > 0 ? burst : s->period_frames;
	info->periods = s->periods;
	return s;
}

int32_t aa_start(void *stream) {
	AaStream *s = (AaStream *)stream;
	pthread_mutex_lock(&s->lock);
	aaudio_result_t result = s->stream != NULL ? aa.request_start(s->stream) : AAUDIO_ERROR_DISCONNECTED;
	s->is_started = result == AAUDIO_OK;
	pthread_mutex_unlock(&s->lock);
	return result;
}

int32_t aa_stop(void *stream) {
	AaStream *s = (AaStream *)stream;
	pthread_mutex_lock(&s->lock);
	s->is_started = 0;
	aaudio_result_t result = AAUDIO_OK;
	if (s->stream != NULL) {
		result = aa.request_stop(s->stream);
		// `requestStop` returns before the callback stops, wait so no callback runs after `Device.stop`
		if (result == AAUDIO_OK && aa.wait_for_state_change != NULL && aa.get_state != NULL) {
			int32_t state = aa.get_state(s->stream);
			for (int i = 0; i < 20 && state != AAUDIO_STREAM_STATE_STOPPED; i++) {
				int32_t next = state;
				if (aa.wait_for_state_change(s->stream, state, &next, 100000000) != AAUDIO_OK) {
					break;
				}
				state = next;
			}
		}
	}
	pthread_mutex_unlock(&s->lock);
	return result;
}
