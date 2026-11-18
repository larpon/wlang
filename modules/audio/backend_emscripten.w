// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

libemaudio :: $system_library 'emscripten'

$c libemaudio {
	#include "@code.dir/backend_emscripten_shim.h"
	$flag .c @code.dir/backend_emscripten_shim.c
}

@[foreign: libemaudio]
struct EmStreamInfo {
	channels      int
	sample_rate   int
	period_frames int
	error         [256]u8
}

fn em_audio_is_supported() int $foreign libemaudio
fn em_audio_open(is_capture int, channels int, sample_rate int, period_pcm_frames int, process &void, notify &void, user &void, info &EmStreamInfo) &void $foreign libemaudio
fn em_audio_start(stream &void) $foreign libemaudio
fn em_audio_stop(stream &void) $foreign libemaudio
fn em_audio_close(stream &void) $foreign libemaudio

c_em_event_unlocked :: 1 // `EM_EVENT_UNLOCKED` of the shim
c_em_event_error :: 2 // `EM_EVENT_ERROR` of the shim

// EmscriptenDevice is the state of an Emscripten device.
struct EmscriptenDevice {
	playback_stream &void
	capture_stream  &void
}

// emscripten_backend returns vtable of Web Audio backend of Emscripten builds.
// Callbacks run on the main thread of the browser. `AudioContext` plays only after a user gesture on the page... *sigh*
fn emscripten_backend() BackendVTable {
	return BackendVTable{
		kind:           .emscripten
		name:           'emscripten'
		context_init_:  fn(ctx &Context) string {
			if em_audio_is_supported() == 0 {
				return 'Web Audio is not available'
			}
			return ''
		}
		device_init_:   fn(d &Device) string {
			cfg :: d.config
			if d.device_type == .loopback {
				return 'loopback devices are not supported'
			}
			if (d.device_type.is_playback() && cfg.playback.share_mode == .exclusive)
				|| (d.device_type.is_capture() && cfg.capture.share_mode == .exclusive) {
				return 'exclusive mode is not supported'
			}
			em := &EmscriptenDevice{
				playback_stream: nil
				capture_stream:  nil
				@allocator:      d.context.allocator
			}
			d.backend_data = em
			if d.device_type.is_capture() {
				em.capture_stream = emscripten_open(d, &d.capture, cfg.capture, true) or {
					d.context.allocator.free(em)
					return err.msg()
				}
			}
			if d.device_type.is_playback() {
				em.playback_stream = emscripten_open(d, &d.playback, cfg.playback, false) or {
					if em.capture_stream != nil {
						em_audio_close(em.capture_stream)
					}
					d.context.allocator.free(em)
					return err.msg()
				}
			}
			return ''
		}
		device_uninit_: fn(d &Device) {
			em := &EmscriptenDevice(d.backend_data)
			if em.playback_stream != nil {
				em_audio_close(em.playback_stream)
			}
			if em.capture_stream != nil {
				em_audio_close(em.capture_stream)
			}
			d.context.allocator.free(em)
		}
		device_start_:  fn(d &Device) string {
			em := &EmscriptenDevice(d.backend_data)
			if em.capture_stream != nil {
				em_audio_start(em.capture_stream)
			}
			if em.playback_stream != nil {
				em_audio_start(em.playback_stream)
			}
			return ''
		}
		device_stop_:   fn(d &Device) string {
			em := &EmscriptenDevice(d.backend_data)
			if em.playback_stream != nil {
				em_audio_stop(em.playback_stream)
			}
			if em.capture_stream != nil {
				em_audio_stop(em.capture_stream)
			}
			return ''
		}
	}
}

fn emscripten_open(d &Device, s &DeviceStream, stream_cfg DeviceStreamConfig, is_capture bool) !&void {
	cfg :: d.config
	// node buffer is a power of 2 so period is guesswork until we have a rate
	rate :: if cfg.sample_rate > 0 { cfg.sample_rate } else { c_default_sample_rate }
	period_pcm_frames :: if cfg.period_pcm_frames > 0 {
		cfg.period_pcm_frames
	} else {
		rate * (if cfg.period_ms > 0 { cfg.period_ms } else { c_default_period_ms }) / 1000
	}
	info := EmStreamInfo{}
	stream :: em_audio_open(if is_capture { 1 } else { 0 }, stream_cfg.channels, cfg.sample_rate, period_pcm_frames, &void(emscripten_on_process), &void(emscripten_on_notify), d, &info)
	if stream == nil {
		return error(cstring_to_wstring(&u8(&info.error[0]), context.error_allocator))
	}
	s.internal_format = .f32
	s.internal_channels = info.channels
	s.internal_sample_rate = info.sample_rate
	s.internal_period_pcm_frames = info.period_frames
	s.internal_periods = 2 // a `ScriptProcessorNode` double buffers
	s.name = if is_capture { 'Web Audio microphone' } else { 'Web Audio output' }
	return stream
}

// emscripten_on_process runs on the main thread of the browser for each buffer of a `ScriptProcessorNode`.
fn emscripten_on_process(user &void, output &void, input &void, pcm_frames int) {
	d := &Device(user)
	d.process(output, input, pcm_frames)
}

fn emscripten_on_notify(user &void, event int) {
	d := &Device(user)
	match event {
		c_em_event_unlocked { d.notify(.unlocked) }
		c_em_event_error { d.notify(.error) }
		else {}
	}
}
