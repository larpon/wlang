// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

libopensl :: $system_library 'OpenSLES'

$c libopensl {
	#include "@code.dir/backend_opensl_shim.h"
	$flag .c @code.dir/backend_opensl_shim.c
	$flag .ld -lOpenSLES
}

@[foreign: libopensl]
struct SLStreamInfo {
	format        int
	channels      int
	sample_rate   int
	period_frames int
	periods       int
	error         [256]u8
}

fn sl_engine_new(error &u8, error_cap int) &void $foreign libopensl
fn sl_engine_free(engine &void) $foreign libopensl
fn sl_open(engine &void, is_capture int, format int, channels int, sample_rate int, period_pcm_frames int, periods int, process &void, user &void, info &SLStreamInfo) &void $foreign libopensl
fn sl_start(stream &void) int $foreign libopensl
fn sl_stop(stream &void) int $foreign libopensl
fn sl_close(stream &void) $foreign libopensl

// OpenSLDevice is the state of an OpenSL ES device.
struct OpenSLDevice {
	playback_stream &void
	capture_stream  &void
}

// opensl_backend returns vtable of the OpenSL ES backend on Android.
// NOTE: OpenSL ES does NOT enumerate devices
fn opensl_backend() BackendVTable {
	return BackendVTable{
		kind:            .opensl
		name:            'opensl'
		context_init_:   fn(ctx &Context) string {
			error_text := [256]u8{}
			ctx.backend_data = sl_engine_new(&error_text[0], 256)
			if ctx.backend_data == nil {
				return cstring_to_wstring(&error_text[0], context.temp_allocator)
			}
			return ''
		}
		context_uninit_: fn(ctx &Context) {
			sl_engine_free(ctx.backend_data)
		}
		device_init_:    fn(d &Device) string {
			cfg :: d.config
			if d.device_type == .loopback {
				return 'loopback devices are not supported'
			}
			if (d.device_type.is_playback() && cfg.playback.share_mode == .exclusive)
				|| (d.device_type.is_capture() && cfg.capture.share_mode == .exclusive) {
				return 'exclusive mode is not supported'
			}
			sl := &OpenSLDevice{
				playback_stream: nil
				capture_stream:  nil
				@allocator:      d.context.allocator
			}
			d.backend_data = sl
			if d.device_type.is_capture() {
				sl.capture_stream = opensl_open(d, &d.capture, cfg.capture, true) or {
					d.context.allocator.free(sl)
					return err.msg()
				}
			}
			if d.device_type.is_playback() {
				sl.playback_stream = opensl_open(d, &d.playback, cfg.playback, false) or {
					if sl.capture_stream != nil {
						sl_close(sl.capture_stream)
					}
					d.context.allocator.free(sl)
					return err.msg()
				}
			}
			return ''
		}
		device_uninit_:  fn(d &Device) {
			sl := &OpenSLDevice(d.backend_data)
			if sl.playback_stream != nil {
				sl_close(sl.playback_stream)
			}
			if sl.capture_stream != nil {
				sl_close(sl.capture_stream)
			}
			d.context.allocator.free(sl)
		}
		device_start_:   fn(d &Device) string {
			sl := &OpenSLDevice(d.backend_data)
			if sl.capture_stream != nil {
				result :: sl_start(sl.capture_stream)
				if result != 0 {
					return 'starting the audio recorder failed (SLresult ${result})'@error
				}
			}
			if sl.playback_stream != nil {
				result :: sl_start(sl.playback_stream)
				if result != 0 {
					if sl.capture_stream != nil {
						sl_stop(sl.capture_stream)
					}
					return 'starting the audio player failed (SLresult ${result})'@error
				}
			}
			return ''
		}
		device_stop_:    fn(d &Device) string {
			sl := &OpenSLDevice(d.backend_data)
			result := 0
			if sl.playback_stream != nil {
				result = sl_stop(sl.playback_stream)
			}
			if sl.capture_stream != nil {
				capture_result :: sl_stop(sl.capture_stream)
				if result == 0 {
					result = capture_result
				}
			}
			if result != 0 {
				return 'stopping failed (SLresult ${result})'@error
			}
			return ''
		}
	}
}

fn opensl_open(d &Device, s &DeviceStream, stream_cfg DeviceStreamConfig, is_capture bool) !&void {
	cfg :: d.config
	rate :: if cfg.sample_rate > 0 { cfg.sample_rate } else { c_default_sample_rate }
	period_pcm_frames :: if cfg.period_pcm_frames > 0 {
		cfg.period_pcm_frames
	} else {
		rate * (if cfg.period_ms > 0 { cfg.period_ms } else { c_default_period_ms }) / 1000
	}
	info := SLStreamInfo{}
	stream :: sl_open(d.context.backend_data, if is_capture { 1 } else { 0 }, int(stream_cfg.format), stream_cfg.channels, rate, period_pcm_frames, cfg.periods, &void(opensl_on_process), d, &info)
	if stream == nil {
		return error(cstring_to_wstring(&u8(&info.error[0]), context.error_allocator))
	}
	s.internal_format = Format(info.format)
	s.internal_channels = info.channels
	s.internal_sample_rate = info.sample_rate
	s.internal_period_pcm_frames = info.period_frames
	s.internal_periods = info.periods
	s.name = if is_capture { 'OpenSL ES audio recorder' } else { 'OpenSL ES audio player' }
	return stream
}

// opensl_on_process runs on the OpenSL ES thread for each buffer of the queue.
fn opensl_on_process(user &void, output &void, input &void, pcm_frames int) {
	d := &Device(user)
	d.process(output, input, pcm_frames)
}
