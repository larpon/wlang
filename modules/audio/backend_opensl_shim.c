// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// OpenSL ES streams of the `audio` module. A stream is an audio player or recorder with an Android simple buffer
// queue of `periods` buffers. Floating point PCM needs API 21 of Android 5. Older versions get 16-bit PCM.

#include "backend_opensl_shim.h"

#include <SLES/OpenSLES.h>
#include <SLES/OpenSLES_Android.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct SlEngine {
	SLObjectItf object;
	SLEngineItf engine;
	SLObjectItf output_mix;
} SlEngine;

typedef struct SlStream {
	SLObjectItf object;
	SLPlayItf play;
	SLRecordItf record;
	SLAndroidSimpleBufferQueueItf queue;
	int is_capture;
	volatile int is_started;
	int frame_bytes;
	int period_frames;
	int periods;
	int next_buffer;
	unsigned char *buffers;
	sl_process_fn process;
	void *user;
} SlStream;

void sl_engine_free(void *engine) {
	SlEngine *e = (SlEngine *)engine;
	if (e == NULL) {
		return;
	}
	if (e->output_mix != NULL) {
		(*e->output_mix)->Destroy(e->output_mix);
	}
	if (e->object != NULL) {
		(*e->object)->Destroy(e->object);
	}
	free(e);
}

void *sl_engine_new(char *error, int32_t error_cap) {
	SlEngine *e = (SlEngine *)calloc(1, sizeof(SlEngine));
	if (e == NULL) {
		snprintf(error, (size_t)error_cap, "out of memory");
		return NULL;
	}
	SLresult result = slCreateEngine(&e->object, 0, NULL, 0, NULL, NULL);
	if (result == SL_RESULT_SUCCESS) {
		result = (*e->object)->Realize(e->object, SL_BOOLEAN_FALSE);
	}
	if (result == SL_RESULT_SUCCESS) {
		result = (*e->object)->GetInterface(e->object, SL_IID_ENGINE, &e->engine);
	}
	if (result != SL_RESULT_SUCCESS) {
		snprintf(error, (size_t)error_cap, "slCreateEngine failed (SLresult %u)", (unsigned)result);
		sl_engine_free(e);
		return NULL;
	}
	result = (*e->engine)->CreateOutputMix(e->engine, &e->output_mix, 0, NULL, NULL);
	if (result == SL_RESULT_SUCCESS) {
		result = (*e->output_mix)->Realize(e->output_mix, SL_BOOLEAN_FALSE);
	}
	if (result != SL_RESULT_SUCCESS) {
		e->output_mix = NULL;
		snprintf(error, (size_t)error_cap, "CreateOutputMix failed (SLresult %u)", (unsigned)result);
		sl_engine_free(e);
		return NULL;
	}
	return e;
}

static unsigned char *sl_buffer(SlStream *s, int index) {
	return s->buffers + (size_t)index * (size_t)s->period_frames * (size_t)s->frame_bytes;
}

// sl_on_buffer runs on the OpenSL ES thread once the queue is done with a buffer.
static void sl_on_buffer(SLAndroidSimpleBufferQueueItf queue, void *context) {
	SlStream *s = (SlStream *)context;
	if (!s->is_started) {
		return;
	}
	unsigned char *buffer = sl_buffer(s, s->next_buffer);
	if (s->is_capture) {
		s->process(s->user, NULL, buffer, s->period_frames);
	} else {
		s->process(s->user, buffer, NULL, s->period_frames);
	}
	(*queue)->Enqueue(queue, buffer, (SLuint32)(s->period_frames * s->frame_bytes));
	s->next_buffer = (s->next_buffer + 1) % s->periods;
}

static SLuint32 sl_channel_mask(int channels) {
	return channels == 1 ? SL_SPEAKER_FRONT_CENTER : (SL_SPEAKER_FRONT_LEFT | SL_SPEAKER_FRONT_RIGHT);
}

// sl_create creates the player or recorder of `s` with PCM of `format` and returns the result.
static SLresult sl_create(SlEngine *e, SlStream *s, int format, int channels, int sample_rate) {
	SLDataLocator_AndroidSimpleBufferQueue queue_locator = {SL_DATALOCATOR_ANDROIDSIMPLEBUFFERQUEUE,
		(SLuint32)s->periods};
	SLDataFormat_PCM pcm;
	memset(&pcm, 0, sizeof(pcm));
	pcm.formatType = SL_DATAFORMAT_PCM;
	pcm.numChannels = (SLuint32)channels;
	pcm.samplesPerSec = (SLuint32)sample_rate * 1000; // milliHertz
	pcm.bitsPerSample = SL_PCMSAMPLEFORMAT_FIXED_16;
	pcm.containerSize = SL_PCMSAMPLEFORMAT_FIXED_16;
	pcm.channelMask = sl_channel_mask(channels);
	pcm.endianness = SL_BYTEORDER_LITTLEENDIAN;
	SLAndroidDataFormat_PCM_EX pcm_float;
	memset(&pcm_float, 0, sizeof(pcm_float));
	pcm_float.formatType = SL_ANDROID_DATAFORMAT_PCM_EX;
	pcm_float.numChannels = (SLuint32)channels;
	pcm_float.sampleRate = (SLuint32)sample_rate * 1000;
	pcm_float.bitsPerSample = SL_PCMSAMPLEFORMAT_FIXED_32;
	pcm_float.containerSize = SL_PCMSAMPLEFORMAT_FIXED_32;
	pcm_float.channelMask = sl_channel_mask(channels);
	pcm_float.endianness = SL_BYTEORDER_LITTLEENDIAN;
	pcm_float.representation = SL_ANDROID_PCM_REPRESENTATION_FLOAT;
	void *pcm_format = format == SL_SHIM_FORMAT_F32 ? (void *)&pcm_float : (void *)&pcm;
	const SLInterfaceID ids[1] = {SL_IID_ANDROIDSIMPLEBUFFERQUEUE};
	const SLboolean required[1] = {SL_BOOLEAN_TRUE};
	if (s->is_capture) {
		SLDataLocator_IODevice device_locator = {SL_DATALOCATOR_IODEVICE, SL_IODEVICE_AUDIOINPUT,
			SL_DEFAULTDEVICEID_AUDIOINPUT, NULL};
		SLDataSource source = {&device_locator, NULL};
		SLDataSink sink = {&queue_locator, pcm_format};
		return (*e->engine)->CreateAudioRecorder(e->engine, &s->object, &source, &sink, 1, ids, required);
	}
	SLDataSource source = {&queue_locator, pcm_format};
	SLDataLocator_OutputMix mix_locator = {SL_DATALOCATOR_OUTPUTMIX, e->output_mix};
	SLDataSink sink = {&mix_locator, NULL};
	return (*e->engine)->CreateAudioPlayer(e->engine, &s->object, &source, &sink, 1, ids, required);
}

void sl_close(void *stream) {
	SlStream *s = (SlStream *)stream;
	if (s == NULL) {
		return;
	}
	s->is_started = 0;
	if (s->object != NULL) {
		// `Destroy` waits until a running callback returns
		(*s->object)->Destroy(s->object);
	}
	free(s->buffers);
	free(s);
}

void *sl_open(void *engine, int32_t is_capture, int32_t format, int32_t channels, int32_t sample_rate,
	int32_t period_frames, int32_t periods, sl_process_fn process, void *user, struct SLStreamInfo *info) {
	SlEngine *e = (SlEngine *)engine;
	memset(info, 0, sizeof(*info));
	SlStream *s = (SlStream *)calloc(1, sizeof(SlStream));
	if (s == NULL) {
		snprintf(info->error, sizeof(info->error), "out of memory");
		return NULL;
	}
	s->is_capture = is_capture;
	s->process = process;
	s->user = user;
	s->periods = periods > 1 ? periods : 2;
	// simple buffer queues play mono and stereo
	channels = channels == 1 ? 1 : 2;
	sample_rate = sample_rate > 0 ? sample_rate : 48000;
	format = format == SL_SHIM_FORMAT_F32 ? SL_SHIM_FORMAT_F32 : SL_SHIM_FORMAT_S16;
	SLresult result = sl_create(e, s, format, channels, sample_rate);
	if (result != SL_RESULT_SUCCESS && format == SL_SHIM_FORMAT_F32) {
		format = SL_SHIM_FORMAT_S16;
		result = sl_create(e, s, format, channels, sample_rate);
	}
	if (result == SL_RESULT_SUCCESS) {
		result = (*s->object)->Realize(s->object, SL_BOOLEAN_FALSE);
	}
	if (result == SL_RESULT_SUCCESS && is_capture) {
		result = (*s->object)->GetInterface(s->object, SL_IID_RECORD, &s->record);
	} else if (result == SL_RESULT_SUCCESS) {
		result = (*s->object)->GetInterface(s->object, SL_IID_PLAY, &s->play);
	}
	if (result == SL_RESULT_SUCCESS) {
		result = (*s->object)->GetInterface(s->object, SL_IID_ANDROIDSIMPLEBUFFERQUEUE, &s->queue);
	}
	if (result == SL_RESULT_SUCCESS) {
		result = (*s->queue)->RegisterCallback(s->queue, sl_on_buffer, s);
	}
	if (result != SL_RESULT_SUCCESS) {
		snprintf(info->error, sizeof(info->error), "creating the OpenSL ES %s failed (SLresult %u)",
			is_capture ? "audio recorder" : "audio player", (unsigned)result);
		sl_close(s);
		return NULL;
	}
	s->frame_bytes = channels * (format == SL_SHIM_FORMAT_F32 ? 4 : 2);
	s->period_frames = period_frames > 0 ? period_frames : sample_rate / 100;
	s->buffers = (unsigned char *)calloc((size_t)s->periods * (size_t)s->period_frames, (size_t)s->frame_bytes);
	if (s->buffers == NULL) {
		snprintf(info->error, sizeof(info->error), "out of memory");
		sl_close(s);
		return NULL;
	}
	info->format = format;
	info->channels = channels;
	info->sample_rate = sample_rate;
	info->period_frames = s->period_frames;
	info->periods = s->periods;
	return s;
}

int32_t sl_start(void *stream) {
	SlStream *s = (SlStream *)stream;
	s->next_buffer = 0;
	s->is_started = 1;
	for (int i = 0; i < s->periods; i++) {
		unsigned char *buffer = sl_buffer(s, i);
		if (!s->is_capture) {
			s->process(s->user, buffer, NULL, s->period_frames);
		}
		SLresult result = (*s->queue)->Enqueue(s->queue, buffer, (SLuint32)(s->period_frames * s->frame_bytes));
		if (result != SL_RESULT_SUCCESS) {
			s->is_started = 0;
			(*s->queue)->Clear(s->queue);
			return (int32_t)result;
		}
	}
	SLresult result = s->is_capture ? (*s->record)->SetRecordState(s->record, SL_RECORDSTATE_RECORDING) :
									  (*s->play)->SetPlayState(s->play, SL_PLAYSTATE_PLAYING);
	if (result != SL_RESULT_SUCCESS) {
		s->is_started = 0;
		(*s->queue)->Clear(s->queue);
	}
	return (int32_t)result;
}

int32_t sl_stop(void *stream) {
	SlStream *s = (SlStream *)stream;
	s->is_started = 0;
	SLresult result = s->is_capture ? (*s->record)->SetRecordState(s->record, SL_RECORDSTATE_STOPPED) :
									  (*s->play)->SetPlayState(s->play, SL_PLAYSTATE_STOPPED);
	(*s->queue)->Clear(s->queue);
	return (int32_t)result;
}
