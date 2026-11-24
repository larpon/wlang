// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

libcoreaudio :: $system_library 'AudioToolbox'

$c libcoreaudio {
	#include "@code.dir/backend_coreaudio_shim.h"
	$flag .c @code.dir/backend_coreaudio_shim.c
	$flag .ld -framework AudioToolbox
	$flag .ld -framework CoreAudio
	$flag .ld -framework CoreFoundation
}

@[foreign: libcoreaudio]
struct CADeviceInfo {
	id              u32
	is_default      int
	channels        int
	sample_rate     int
	sample_rate_min int
	sample_rate_max int
	name            [256]u8
}

@[foreign: libcoreaudio]
struct CAStreamInfo {
	channels      int
	sample_rate   int
	period_frames int
	periods       int
	name          [256]u8
	error         [256]u8
}

fn ca_device_count(is_capture int) int $foreign libcoreaudio
fn ca_device_info(is_capture int, index int, info &CADeviceInfo) int $foreign libcoreaudio
fn ca_open(is_capture int, device_id u32, channels int, sample_rate int, period_pcm_frames int, period_ms int, periods int, process &void, notify &void, user &void, info &CAStreamInfo) &void $foreign libcoreaudio
fn ca_start(stream &void) int $foreign libcoreaudio
fn ca_stop(stream &void) int $foreign libcoreaudio
fn ca_close(stream &void) $foreign libcoreaudio

c_ca_event_rerouted :: 1 // `CA_EVENT_REROUTED` of the shim
c_ca_event_error :: 2 // `CA_EVENT_ERROR` of the shim

// CoreAudioDevice is the state of a Core Audio device.
struct CoreAudioDevice {
	playback_stream &void
	capture_stream  &void
}

fn coreaudio_backend() BackendVTable {
	return BackendVTable{
		kind:           .coreaudio
		name:           'coreaudio'
		enumerate_:     fn(ctx &Context, device_type DeviceType, out &[]DeviceInfo) {
			is_capture :: if device_type.is_capture() && device_type != .duplex { 1 } else { 0 }
			for i in 0..ca_device_count(is_capture) {
				info := CADeviceInfo{}
				if ca_device_info(is_capture, i, &info) == 0 {
					continue
				}
				out << DeviceInfo{
					id:              '${info.id}'@(out.allocator)
					name:            cstring_to_wstring(&info.name[0], out.allocator)
					is_default:      info.is_default != 0
					device_type:     device_type
					format:          .f32
					channels_min:    1
					channels_max:    info.channels
					sample_rate_min: info.sample_rate_min
					sample_rate_max: info.sample_rate_max
				}
			}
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
			ca := &CoreAudioDevice{
				playback_stream: nil
				capture_stream:  nil
				@allocator:      d.context.allocator
			}
			d.backend_data = ca
			if d.device_type.is_capture() {
				ca.capture_stream = coreaudio_open(d, &d.capture, cfg.capture, true) or {
					d.context.allocator.free(ca)
					return err.msg()
				}
			}
			if d.device_type.is_playback() {
				ca.playback_stream = coreaudio_open(d, &d.playback, cfg.playback, false) or {
					if ca.capture_stream != nil {
						ca_close(ca.capture_stream)
					}
					d.context.allocator.free(ca)
					return err.msg()
				}
			}
			return ''
		}
		device_uninit_: fn(d &Device) {
			ca := &CoreAudioDevice(d.backend_data)
			if ca.playback_stream != nil {
				ca_close(ca.playback_stream)
				d.context.allocator.free(d.playback.name.str)
			}
			if ca.capture_stream != nil {
				ca_close(ca.capture_stream)
				d.context.allocator.free(d.capture.name.str)
			}
			d.context.allocator.free(ca)
		}
		device_start_:  fn(d &Device) string {
			ca := &CoreAudioDevice(d.backend_data)
			// capture starts first so duplex device has input before the first playback period
			if ca.capture_stream != nil {
				status :: ca_start(ca.capture_stream)
				if status != 0 {
					return 'AudioOutputUnitStart of capture failed (OSStatus ${status})'@error
				}
			}
			if ca.playback_stream != nil {
				status :: ca_start(ca.playback_stream)
				if status != 0 {
					if ca.capture_stream != nil {
						ca_stop(ca.capture_stream)
					}
					return 'AudioOutputUnitStart of playback failed (OSStatus ${status})'@error
				}
			}
			return ''
		}
		device_stop_:   fn(d &Device) string {
			ca := &CoreAudioDevice(d.backend_data)
			status := 0
			if ca.playback_stream != nil {
				status = ca_stop(ca.playback_stream)
			}
			if ca.capture_stream != nil {
				capture_status :: ca_stop(ca.capture_stream)
				if status == 0 {
					status = capture_status
				}
			}
			if status != 0 {
				return 'AudioOutputUnitStop failed (OSStatus ${status})'@error
			}
			return ''
		}
	}
}

fn coreaudio_open(d &Device, s &DeviceStream, stream_cfg DeviceStreamConfig, is_capture bool) !&void {
	cfg :: d.config
	device_id :: if stream_cfg.device_id == '' { u32(0) } else { u32(stream_cfg.device_id.int()) }
	info := CAStreamInfo{}
	stream :: ca_open(if is_capture { 1 } else { 0 }, device_id, stream_cfg.channels, cfg.sample_rate, cfg.period_pcm_frames, cfg.period_ms, cfg.periods, &void(coreaudio_on_process), &void(coreaudio_on_notify), d, &info)
	if stream == nil {
		return error(cstring_to_wstring(&u8(&info.error[0]), context.error_allocator))
	}
	// client side of the unit is always interleaved `f32`
	s.internal_format = .f32
	s.internal_channels = info.channels
	s.internal_sample_rate = info.sample_rate
	s.internal_period_pcm_frames = info.period_frames
	s.internal_periods = info.periods
	s.name = cstring_to_wstring(&info.name[0], d.context.allocator)
	return stream
}

// coreaudio_on_process runs on the Core Audio IO thread for each buffer of a unit.
fn coreaudio_on_process(user &void, output &void, input &void, pcm_frames int) {
	d := &Device(user)
	d.process(output, input, pcm_frames)
}

fn coreaudio_on_notify(user &void, event int) {
	d := &Device(user)
	match event {
		c_ca_event_rerouted { d.notify(.rerouted) }
		c_ca_event_error { d.notify(.error) }
		else {}
	}
}
