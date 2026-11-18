// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

libaaudio :: $system_library 'aaudio'

$c libaaudio {
	#include "@code.dir/backend_aaudio_shim.h"
	$flag .c @code.dir/backend_aaudio_shim.c
	$flag .ld -ldl
}

@[foreign: libaaudio]
struct AAStreamInfo {
	format        int
	channels      int
	sample_rate   int
	period_frames int
	periods       int
	error         [256]u8
}

fn aa_load() int $foreign libaaudio
fn aa_unload() $foreign libaaudio
fn aa_open(is_capture int, device_id int, format int, channels int, sample_rate int, period_pcm_frames int, period_ms int, periods int, is_exclusive int, is_low_latency int, process &void, notify &void, user &void, info &AAStreamInfo) &void $foreign libaaudio
fn aa_start(stream &void) int $foreign libaaudio
fn aa_stop(stream &void) int $foreign libaaudio
fn aa_close(stream &void) $foreign libaaudio
fn aa_result_text(result int) &u8 $foreign libaaudio

c_aa_event_rerouted :: 1 // `AA_EVENT_REROUTED` of the shim
c_aa_event_error :: 2 // `AA_EVENT_ERROR` of the shim

// AAudioDevice is the state of an AAudio device
struct AAudioDevice {
	playback_stream &void
	capture_stream  &void
}

// aaudio_backend returns vtable of the AAudio backend of Android 8+. It loads `libaaudio.so` at run time.
// AAudio does not enumerate devices, so the backend lists only the default devices.
fn aaudio_backend() BackendVTable {
	return BackendVTable{
		kind:            .aaudio
		name:            'aaudio'
		context_init_:   fn(ctx &Context) string {
			if aa_load() == 0 {
				return 'libaaudio.so could not be loaded'
			}
			return ''
		}
		context_uninit_: fn(ctx &Context) {
			aa_unload()
		}
		device_init_:    fn(d &Device) string {
			cfg :: d.config
			if d.device_type == .loopback {
				return 'loopback devices are not supported'
			}
			aa := &AAudioDevice{
				playback_stream: nil
				capture_stream:  nil
				@allocator:      d.context.allocator
			}
			d.backend_data = aa
			if d.device_type.is_capture() {
				aa.capture_stream = aaudio_open(d, &d.capture, cfg.capture, true) or {
					d.context.allocator.free(aa)
					return err.msg()
				}
			}
			if d.device_type.is_playback() {
				aa.playback_stream = aaudio_open(d, &d.playback, cfg.playback, false) or {
					if aa.capture_stream != nil {
						aa_close(aa.capture_stream)
					}
					d.context.allocator.free(aa)
					return err.msg()
				}
			}
			return ''
		}
		device_uninit_:  fn(d &Device) {
			aa := &AAudioDevice(d.backend_data)
			if aa.playback_stream != nil {
				aa_close(aa.playback_stream)
			}
			if aa.capture_stream != nil {
				aa_close(aa.capture_stream)
			}
			d.context.allocator.free(aa)
		}
		device_start_:   fn(d &Device) string {
			aa := &AAudioDevice(d.backend_data)
			if aa.capture_stream != nil {
				result :: aa_start(aa.capture_stream)
				if result != 0 {
					return 'AAudioStream_requestStart of capture failed: ${aaudio_result_text(result)}'@error
				}
			}
			if aa.playback_stream != nil {
				result :: aa_start(aa.playback_stream)
				if result != 0 {
					if aa.capture_stream != nil {
						aa_stop(aa.capture_stream)
					}
					return 'AAudioStream_requestStart of playback failed: ${aaudio_result_text(result)}'@error
				}
			}
			return ''
		}
		device_stop_:    fn(d &Device) string {
			aa := &AAudioDevice(d.backend_data)
			result := 0
			if aa.playback_stream != nil {
				result = aa_stop(aa.playback_stream)
			}
			if aa.capture_stream != nil {
				capture_result :: aa_stop(aa.capture_stream)
				if result == 0 {
					result = capture_result
				}
			}
			if result != 0 {
				return 'AAudioStream_requestStop failed: ${aaudio_result_text(result)}'@error
			}
			return ''
		}
	}
}

fn aaudio_result_text(result int) string {
	return cstring_to_wstring(aa_result_text(result), context.error_allocator)
}

fn aaudio_open(d &Device, s &DeviceStream, stream_cfg DeviceStreamConfig, is_capture bool) !&void {
	cfg :: d.config
	device_id :: if stream_cfg.device_id == '' { 0 } else { stream_cfg.device_id.int() }
	info := AAStreamInfo{}
	stream :: aa_open(if is_capture { 1 } else { 0 }, device_id, int(stream_cfg.format), stream_cfg.channels, cfg.sample_rate, cfg.period_pcm_frames, cfg.period_ms, cfg.periods, if stream_cfg.share_mode == .exclusive { 1 } else { 0 }, if cfg.performance_profile == .low_latency { 1 } else { 0 }, &void(aaudio_on_process), &void(aaudio_on_notify), d, &info)
	if stream == nil {
		return error(cstring_to_wstring(&u8(&info.error[0]), context.error_allocator))
	}
	s.internal_format = Format(info.format)
	s.internal_channels = info.channels
	s.internal_sample_rate = info.sample_rate
	s.internal_period_pcm_frames = info.period_frames
	s.internal_periods = info.periods
	s.name = if is_capture { 'AAudio capture device' } else { 'AAudio playback device' }
	return stream
}

// aaudio_on_process runs on the AAudio callback thread for each burst of a stream.
fn aaudio_on_process(user &void, output &void, input &void, pcm_frames int) {
	d := &Device(user)
	d.process(output, input, pcm_frames)
}

fn aaudio_on_notify(user &void, event int) {
	d := &Device(user)
	match event {
		c_aa_event_rerouted { d.notify(.rerouted) }
		c_aa_event_error { d.notify(.error) }
		else {}
	}
}
