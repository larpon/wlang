// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

dsound_shim :: $system_library 'kernel32'

$c dsound_shim {
	#include "@code.dir/backend_dsound_shim.h"
	$flag .c @code.dir/backend_dsound_shim.c
	$flag .ld -lkernel32
}

fn dsound_load() int $foreign dsound_shim
fn dsound_enumerate(is_capture int, index int, id &char, id_cap int, is_default &int, info &void) int $foreign dsound_shim
fn dsound_open(id &char, id_len int, is_capture int, format int, channels int, sample_rate int, period_us int, periods int, info &void, err &char, err_cap int) &void $foreign dsound_shim
fn dsound_close(stream &void) $foreign dsound_shim
fn dsound_start(stream &void) int $foreign dsound_shim
fn dsound_stop(stream &void) $foreign dsound_shim
fn dsound_write(stream &void, src &void, pcm_frames int) int $foreign dsound_shim
fn dsound_read(stream &void, dst &void, pcm_frames int) int $foreign dsound_shim

c_dsound_min_period_us :: 20000 // shortest period of the cursor polls with `Sleep`
c_dsound_min_periods :: 4 // fewest periods of buffer

// DSoundDevice is the state of a DirectSound device.
struct DSoundDevice {
	playback_stream &void
	capture_stream  &void
}

// dsound_backend returns vtable of the DirectSound backend. The device thread polls its looping secondary and
// capture buffers.
fn dsound_backend() BackendVTable {
	return BackendVTable{
		kind:           .dsound
		name:           'dsound'
		context_init_:  fn(ctx &Context) string {
			if dsound_load() == 0 {
				return 'dsound.dll could not be loaded'
			}
			return ''
		}
		enumerate_:     fn(ctx &Context, device_type DeviceType, out &[]DeviceInfo) {
			is_capture :: if device_type == .capture { 1 } else { 0 }
			for index := 0; true; index++ {
				id_buf := [c_win_id_cap]u8{}
				info := WinStreamInfo{}
				is_default := 0
				if dsound_enumerate(is_capture, index, &char(&id_buf[0]), c_win_id_cap, &is_default, &info) == 0 {
					break
				}
				out << win_device_info(&id_buf[0], is_default != 0, device_type, &info, out.allocator)
			}
		}
		device_init_:   fn(d &Device) string {
			if d.device_type == .loopback {
				return 'loopback devices need WASAPI'
			}
			dd := &DSoundDevice{
				playback_stream: nil
				capture_stream:  nil
				@allocator:      d.context.allocator
			}
			d.backend_data = dd
			if d.device_type.is_playback() {
				dd.playback_stream = dsound_open_stream(d, &d.playback, d.config.playback, 0) or {
					dsound_device_uninit(d)
					return err.msg()
				}
			}
			if d.device_type.is_capture() {
				dd.capture_stream = dsound_open_stream(d, &d.capture, d.config.capture, 1) or {
					dsound_device_uninit(d)
					return err.msg()
				}
			}
			return ''
		}
		device_uninit_: dsound_device_uninit
		device_start_:  fn(d &Device) string {
			dd :: &DSoundDevice(d.backend_data)
			for stream in [2]&void{dd.capture_stream, dd.playback_stream} {
				if stream != nil {
					hr :: dsound_start(stream)
					if hr < 0 {
						return 'starting the DirectSound buffer failed (0x${u32(hr):08x})'@(context.temp_allocator)
					}
				}
			}
			return ''
		}
		device_stop_:   fn(d &Device) string {
			dd :: &DSoundDevice(d.backend_data)
			for stream in [2]&void{dd.capture_stream, dd.playback_stream} {
				if stream != nil {
					dsound_stop(stream)
				}
			}
			return ''
		}
		write_:         fn(d &Device, src &void, pcm_frames int) int {
			return dsound_write((&DSoundDevice(d.backend_data)).playback_stream, src, pcm_frames)
		}
		read_:          fn(d &Device, dst &void, pcm_frames int) int {
			return dsound_read((&DSoundDevice(d.backend_data)).capture_stream, dst, pcm_frames)
		}
	}
}

fn dsound_open_stream(d &Device, s &DeviceStream, cfg DeviceStreamConfig, is_capture int) !&void {
	info := WinStreamInfo{}
	err_buf := [c_win_error_cap]u8{}
	period_us :: if win_period_us(d) > c_dsound_min_period_us { win_period_us(d) } else { c_dsound_min_period_us }
	periods :: if d.config.periods > c_dsound_min_periods { d.config.periods } else { c_dsound_min_periods }
	stream :: dsound_open(&char(cfg.device_id.str), int(cfg.device_id.len), is_capture, int(cfg.format), cfg.channels, d.config.sample_rate, period_us, periods, &info, &char(&err_buf[0]), c_win_error_cap)
	if stream == nil {
		return error(cstring_to_wstring(&err_buf[0], context.temp_allocator))
	}
	win_set_stream(d, s, &info)
	return stream
}

fn dsound_device_uninit(d &Device) {
	dd :: &DSoundDevice(d.backend_data)
	if dd.playback_stream != nil {
		dsound_close(dd.playback_stream)
	}
	if dd.capture_stream != nil {
		dsound_close(dd.capture_stream)
	}
	win_free_names(d)
	d.context.allocator.free(dd)
}
