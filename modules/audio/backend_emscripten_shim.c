// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Web Audio streams of the `audio` module for Emscripten builds with `-os wasm32_emcc`. Each stream is an
// `AudioContext` with a `ScriptProcessorNode`. The node calls `w_audio_em_process` on the main thread, so the shim
// does not need pthreads or audio worklets. Capture asks for the microphone with `getUserMedia`.

#include "backend_emscripten_shim.h"

#include <emscripten.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct EmStream {
	int id; // key of stream in `Module.wAudio.streams`
	int is_capture;
	int channels;
	int frames;
	float *buffer; // `frames` interleaved frames
	em_process_fn process;
	em_notify_fn notify;
	void *user;
} EmStream;

// w_audio_em_process is called by the `onaudioprocess` handler after the handler fills `s->buffer` or before it reads `s->buffer`.
EMSCRIPTEN_KEEPALIVE void w_audio_em_process(EmStream *s, int32_t frames) {
	if (s->is_capture) {
		s->process(s->user, NULL, s->buffer, frames);
	} else {
		s->process(s->user, s->buffer, NULL, frames);
	}
}

EMSCRIPTEN_KEEPALIVE void w_audio_em_notify(EmStream *s, int32_t event) {
	if (s->notify != NULL) {
		s->notify(s->user, event);
	}
}

EM_JS(int32_t, w_audio_em_js_is_supported, (void), {
	return (typeof AudioContext !== 'undefined' || typeof webkitAudioContext !== 'undefined') ? 1 : 0;
});

// w_audio_em_js_open returns the id of a new stream, or a value `<= 0` on failure.
EM_JS(int32_t, w_audio_em_js_open, (EmStream *stream, int32_t is_capture, int32_t channels, int32_t sample_rate,
	int32_t frames, float *buffer), {
	const ContextClass = typeof AudioContext !== 'undefined' ? AudioContext : webkitAudioContext;
	if (!Module.wAudio) {
		Module.wAudio = {streams: {}, next: 1, isUnlocked: false};
		// browsers start `AudioContext` as suspended until user interaction activates the sound. Then resume all started streams
		const unlock = () => {
			const state = Module.wAudio;
			for (const id in state.streams) {
				const s = state.streams[id];
				if (s.isStarted && s.ctx.state !== 'running') {
					s.ctx.resume().then(() => {
						if (!s.isUnlocked && s.isStarted) {
							s.isUnlocked = true;
							_w_audio_em_notify(s.ptr, 1);
						}
					});
				}
			}
		};
		for (const name of ['touchend', 'click', 'keydown', 'pointerup']) {
			if (typeof document !== 'undefined') {
				document.addEventListener(name, unlock, true);
			}
		}
	}
	let ctx = null;
	try {
		const options = {latencyHint: 'interactive'};
		if (sample_rate > 0) {
			options.sampleRate = sample_rate;
		}
		ctx = new ContextClass(options);
	} catch (e) {
		try {
			ctx = new ContextClass();
		} catch (e2) {
			return 0;
		}
	}
	ctx.suspend();
	const s = {ptr: stream, ctx: ctx, isCapture: is_capture != 0, isStarted: false, isUnlocked: false,
		channels: channels, frames: frames, buffer: buffer, node: null, source: null, media: null};
	// capture node keeps silent outputs, some browsers only process nodes connected to the destination *sigh*
	s.node = ctx.createScriptProcessor(frames, s.isCapture ? channels : 0, channels);
	s.node.onaudioprocess = (e) => {
		const out = e.outputBuffer;
		const n = out.length;
		if (!s.isStarted) {
			for (let ch = 0; ch < out.numberOfChannels; ch++) {
				out.getChannelData(ch).fill(0);
			}
			return;
		}
		if (s.isCapture) {
			const input = e.inputBuffer;
			// look up `HEAPF32` changes each period if the memory grows
			const base = s.buffer >> 2;
			for (let ch = 0; ch < s.channels; ch++) {
				const src = ch < input.numberOfChannels ? input.getChannelData(ch) : null;
				for (let i = 0; i < n; i++) {
					HEAPF32[base + i * s.channels + ch] = src ? src[i] : 0;
				}
			}
			_w_audio_em_process(s.ptr, n);
			for (let ch = 0; ch < out.numberOfChannels; ch++) {
				out.getChannelData(ch).fill(0);
			}
			return;
		}
		_w_audio_em_process(s.ptr, n);
		const base = s.buffer >> 2;
		for (let ch = 0; ch < out.numberOfChannels; ch++) {
			const dst = out.getChannelData(ch);
			for (let i = 0; i < n; i++) {
				dst[i] = HEAPF32[base + i * s.channels + ch];
			}
		}
	};
	s.node.connect(ctx.destination);
	const id = Module.wAudio.next++;
	Module.wAudio.streams[id] = s;
	if (s.isCapture) {
		if (typeof navigator === 'undefined' || !navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
			delete Module.wAudio.streams[id];
			s.node.disconnect();
			ctx.close();
			return -1;
		}
		navigator.mediaDevices.getUserMedia({audio: {channelCount: channels}, video: false}).then((media) => {
			if (!Module.wAudio.streams[id]) {
				media.getTracks().forEach((track) => track.stop());
				return;
			}
			s.media = media;
			s.source = ctx.createMediaStreamSource(media);
			s.source.connect(s.node);
		}).catch(() => {
			_w_audio_em_notify(s.ptr, 2);
		});
	}
	return id;
});

EM_JS(int32_t, w_audio_em_js_sample_rate, (int32_t id), {
	return Module.wAudio.streams[id].ctx.sampleRate | 0;
});

EM_JS(void, w_audio_em_js_start, (int32_t id), {
	const s = Module.wAudio.streams[id];
	s.isStarted = true;
	s.ctx.resume().then(() => {
		if (!s.isUnlocked && s.isStarted && s.ctx.state === 'running') {
			s.isUnlocked = true;
			_w_audio_em_notify(s.ptr, 1);
		}
	}).catch(() => {});
});

EM_JS(void, w_audio_em_js_stop, (int32_t id), {
	const s = Module.wAudio.streams[id];
	s.isStarted = false;
	s.ctx.suspend();
});

EM_JS(void, w_audio_em_js_close, (int32_t id), {
	const s = Module.wAudio.streams[id];
	delete Module.wAudio.streams[id];
	s.isStarted = false;
	s.node.onaudioprocess = null;
	s.node.disconnect();
	if (s.source) {
		s.source.disconnect();
	}
	if (s.media) {
		s.media.getTracks().forEach((track) => track.stop());
	}
	s.ctx.close();
});

int32_t em_audio_is_supported(void) {
	return w_audio_em_js_is_supported();
}

// em_buffer_frames returns the `ScriptProcessorNode` buffer size for `frames`.
// Sizes in 256..16384 is a power of 2
static int em_buffer_frames(int frames) {
	int size = 256;
	while (size < frames && size < 16384) {
		size *= 2;
	}
	return size;
}

void *em_audio_open(int32_t is_capture, int32_t channels, int32_t sample_rate, int32_t period_frames,
	em_process_fn process, em_notify_fn notify, void *user, struct EmStreamInfo *info) {
	memset(info, 0, sizeof(*info));
	EmStream *s = (EmStream *)calloc(1, sizeof(EmStream));
	if (s == NULL) {
		snprintf(info->error, sizeof(info->error), "out of memory");
		return NULL;
	}
	s->is_capture = is_capture;
	s->channels = channels > 0 ? channels : (is_capture ? 1 : 2);
	if (s->channels > 32) {
		s->channels = 32;
	}
	s->frames = em_buffer_frames(period_frames > 0 ? period_frames : 1024);
	s->process = process;
	s->notify = notify;
	s->user = user;
	s->buffer = (float *)calloc((size_t)s->frames * (size_t)s->channels, sizeof(float));
	if (s->buffer == NULL) {
		snprintf(info->error, sizeof(info->error), "out of memory");
		free(s);
		return NULL;
	}
	s->id = w_audio_em_js_open(s, is_capture, s->channels, sample_rate, s->frames, s->buffer);
	if (s->id <= 0) {
		snprintf(info->error, sizeof(info->error), s->id < 0 ? "getUserMedia is not available" :
			"creating an AudioContext failed");
		free(s->buffer);
		free(s);
		return NULL;
	}
	info->channels = s->channels;
	info->sample_rate = w_audio_em_js_sample_rate(s->id);
	info->period_frames = s->frames;
	return s;
}

void em_audio_start(void *stream) {
	w_audio_em_js_start(((EmStream *)stream)->id);
}

void em_audio_stop(void *stream) {
	w_audio_em_js_stop(((EmStream *)stream)->id);
}

void em_audio_close(void *stream) {
	EmStream *s = (EmStream *)stream;
	w_audio_em_js_close(s->id);
	free(s->buffer);
	free(s);
}
