// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import time

// NullDevice is the state of a null backend device.
struct NullDevice {
	next_ns u64
}

// null_backend returns vtable of the null backend.
fn null_backend() BackendVTable {
	return BackendVTable{
		kind:           .null
		name:           'null'
		enumerate_:     fn(ctx &Context, device_type DeviceType, out &[]DeviceInfo) {
			out << DeviceInfo{
				id:              'null'
				name:            'Null device'
				is_default:      true
				device_type:     device_type
				format:          .f32
				channels_min:    1
				channels_max:    c_max_channels
				sample_rate_min: 8000
				sample_rate_max: 384000
			}
		}
		device_init_:   fn(d &Device) string {
			cfg :: d.config
			rate :: if cfg.sample_rate > 0 { cfg.sample_rate } else { c_default_sample_rate }
			period :: if cfg.period_pcm_frames > 0 { cfg.period_pcm_frames } else { rate * cfg.period_ms / 1000 }
			for s in [2]&DeviceStream{&d.playback, &d.capture} {
				s.internal_format = .f32
				s.internal_channels = if s.channels > 0 { s.channels } else { c_default_channels }
				s.internal_sample_rate = rate
				s.internal_period_pcm_frames = if period > 0 { period } else { 1 }
				s.internal_periods = if cfg.periods > 0 { cfg.periods } else { c_default_periods }
				s.name = 'Null device'
			}
			d.backend_data = d.context.allocator.alloc(u64($sizeof(NullDevice)))
			return ''
		}
		device_uninit_: fn(d &Device) {
			d.context.allocator.free(d.backend_data)
		}
		device_start_:  fn(d &Device) string {
			(&NullDevice(d.backend_data)).next_ns = time.sys_mono_now()
			return ''
		}
		write_:         fn(d &Device, src &void, pcm_frames int) int {
			null_wait(d, pcm_frames, d.playback.internal_sample_rate)
			return pcm_frames
		}
		read_:          fn(d &Device, dst &void, pcm_frames int) int {
			s :: &d.capture
			silence_pcm(dst, s.internal_format, i64(pcm_frames * s.internal_channels))
			if d.device_type != .duplex {
				null_wait(d, pcm_frames, s.internal_sample_rate)
			}
			return pcm_frames
		}
	}
}

fn null_wait(d &Device, pcm_frames int, rate int) {
	nd := &NullDevice(d.backend_data)
	nd.next_ns += u64(i64(pcm_frames) * time.second / i64(rate))
	now :: time.sys_mono_now()
	if nd.next_ns > now {
		time.sleep(time.Duration(i64(nd.next_ns - now)))
	} else if now - nd.next_ns > u64(time.second) {
		// if stall / far behind just sync/restart
		nd.next_ns = now
	}
}
