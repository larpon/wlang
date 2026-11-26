// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

wasapi_shim :: $system_library 'kernel32'

$c wasapi_shim {
	#include "@code.dir/backend_wasapi_shim.h"
	$flag .c @code.dir/backend_wasapi_shim.c
	$flag .ld -lkernel32
}

fn wasapi_context_init(err &char, err_cap int) &void $foreign wasapi_shim
fn wasapi_context_uninit(ctx &void) $foreign wasapi_shim
fn wasapi_enumerate(ctx &void, is_capture int, index int, id &char, id_cap int, is_default &int, info &void) int $foreign wasapi_shim
fn wasapi_open(ctx &void, id &char, id_len int, direction int, is_exclusive int, format int, channels int, sample_rate int, period_us int, periods int, info &void, err &char, err_cap int) &void $foreign wasapi_shim
fn wasapi_close(stream &void) $foreign wasapi_shim
fn wasapi_start(stream &void) int $foreign wasapi_shim
fn wasapi_stop(stream &void) $foreign wasapi_shim
fn wasapi_write(stream &void, src &void, pcm_frames int) int $foreign wasapi_shim
fn wasapi_read(stream &void, dst &void, pcm_frames int) int $foreign wasapi_shim

c_win_error_cap :: 256 // bytes of the error message buffer for C shims
c_win_id_cap :: 512 // bytes of the device id buffer for C shims
c_win_speaker_bits :: 18 // speaker positions of a WAVEFORMATEXTENSIBLE channel mask

// WinStreamInfo is `WAudioStreamInfo` in C.
// WinStreamInfo represents the format of a stream opened by C shim.
struct WinStreamInfo {
	format            int // ordinal of `Format`
	channels          int
	sample_rate       int
	channel_mask      u32
	period_pcm_frames int
	periods           int
	name              [256]u8
}

// WASAPIDevice is state of a WASAPI device.
struct WASAPIDevice {
	playback_stream &void
	capture_stream  &void
}

// wasapi_backend returns vtable of the WASAPI backend.
// NOTE: streams are event driven in shared or exclusive mode. loopback capture is supported
fn wasapi_backend() BackendVTable {
	return BackendVTable{
		kind:            .wasapi
		name:            'wasapi'
		context_init_:   fn(ctx &Context) string {
			err_buf := [c_win_error_cap]u8{}
			ctx.backend_data = wasapi_context_init(&char(&err_buf[0]), c_win_error_cap)
			if ctx.backend_data == nil {
				return cstring_to_wstring(&err_buf[0], context.temp_allocator)
			}
			return ''
		}
		context_uninit_: fn(ctx &Context) {
			wasapi_context_uninit(ctx.backend_data)
		}
		enumerate_:      fn(ctx &Context, device_type DeviceType, out &[]DeviceInfo) {
			is_capture :: if device_type == .capture { 1 } else { 0 }
			for index := 0; true; index++ {
				id_buf := [c_win_id_cap]u8{}
				info := WinStreamInfo{}
				is_default := 0
				if wasapi_enumerate(ctx.backend_data, is_capture, index, &char(&id_buf[0]), c_win_id_cap, &is_default, &info) == 0 {
					break
				}
				out << win_device_info(&id_buf[0], is_default != 0, device_type, &info, out.allocator)
			}
		}
		device_init_:    fn(d &Device) string {
			wd := &WASAPIDevice{
				playback_stream: nil
				capture_stream:  nil
				@allocator:      d.context.allocator
			}
			d.backend_data = wd
			if d.device_type.is_playback() {
				wd.playback_stream = wasapi_open_stream(d, &d.playback, d.config.playback, 0) or {
					wasapi_device_uninit(d)
					return err.msg()
				}
			}
			if d.device_type.is_capture() {
				direction :: if d.device_type == .loopback { 2 } else { 1 }
				wd.capture_stream = wasapi_open_stream(d, &d.capture, d.config.capture, direction) or {
					wasapi_device_uninit(d)
					return err.msg()
				}
			}
			return ''
		}
		device_uninit_:  wasapi_device_uninit
		device_start_:   fn(d &Device) string {
			wd :: &WASAPIDevice(d.backend_data)
			for stream in [2]&void{wd.capture_stream, wd.playback_stream} {
				if stream != nil {
					hr :: wasapi_start(stream)
					if hr < 0 {
						return 'IAudioClient::Start failed (0x${u32(hr):08x})'@(context.temp_allocator)
					}
				}
			}
			return ''
		}
		device_stop_:    fn(d &Device) string {
			wd :: &WASAPIDevice(d.backend_data)
			for stream in [2]&void{wd.capture_stream, wd.playback_stream} {
				if stream != nil {
					wasapi_stop(stream)
				}
			}
			return ''
		}
		write_:          fn(d &Device, src &void, pcm_frames int) int {
			return wasapi_write((&WASAPIDevice(d.backend_data)).playback_stream, src, pcm_frames)
		}
		read_:           fn(d &Device, dst &void, pcm_frames int) int {
			return wasapi_read((&WASAPIDevice(d.backend_data)).capture_stream, dst, pcm_frames)
		}
	}
}

fn wasapi_open_stream(d &Device, s &DeviceStream, cfg DeviceStreamConfig, direction int) !&void {
	info := WinStreamInfo{}
	err_buf := [c_win_error_cap]u8{}
	is_exclusive :: if cfg.share_mode == .exclusive { 1 } else { 0 }
	stream :: wasapi_open(d.context.backend_data, &char(cfg.device_id.str), int(cfg.device_id.len), direction, is_exclusive, int(cfg.format), cfg.channels, d.config.sample_rate, win_period_us(d), d.config.periods, &info, &char(&err_buf[0]), c_win_error_cap)
	if stream == nil {
		return error(cstring_to_wstring(&err_buf[0], context.temp_allocator))
	}
	win_set_stream(d, s, &info)
	return stream
}

fn wasapi_device_uninit(d &Device) {
	wd :: &WASAPIDevice(d.backend_data)
	if wd.playback_stream != nil {
		wasapi_close(wd.playback_stream)
	}
	if wd.capture_stream != nil {
		wasapi_close(wd.capture_stream)
	}
	win_free_names(d)
	d.context.allocator.free(wd)
}

// win_period_us returns the period of `d` in microseconds. It uses 48 kHz for `period_pcm_frames` at native rate.
fn win_period_us(d &Device) int {
	cfg :: d.config
	if cfg.period_pcm_frames > 0 {
		rate :: if cfg.sample_rate > 0 { cfg.sample_rate } else { c_default_sample_rate }
		return int(i64(cfg.period_pcm_frames) * 1000000 / i64(rate))
	}
	period_ms :: if cfg.period_ms > 0 { cfg.period_ms } else { c_default_period_ms }
	return period_ms * 1000
}

fn win_set_stream(d &Device, s &DeviceStream, info &WinStreamInfo) {
	s.internal_format = Format(info.format)
	s.internal_channels = info.channels
	s.internal_sample_rate = info.sample_rate
	s.internal_channel_map = win_channel_map(info.channel_mask, info.channels)
	s.internal_period_pcm_frames = info.period_pcm_frames
	s.internal_periods = info.periods
	s.name = cstring_to_wstring(&info.name[0], d.context.allocator)
}

fn win_free_names(d &Device) {
	for s in [2]&DeviceStream{&d.playback, &d.capture} {
		if s.name.len > 0 {
			d.context.allocator.free(s.name.str)
			s.name = ''
		}
	}
}

// win_device_info returns info of a device that a C shim enumerated.
// NOTE: strings are allocated via `a`.
fn win_device_info(id &u8, is_default bool, device_type DeviceType, info &WinStreamInfo, a mem.Allocator) DeviceInfo {
	return DeviceInfo{
		id:              cstring_to_wstring(id, a)
		name:            cstring_to_wstring(&info.name[0], a)
		is_default:      is_default
		device_type:     device_type
		format:          Format(info.format)
		channels_min:    if info.channels > 0 { info.channels } else { 1 }
		channels_max:    if info.channels > 0 { info.channels } else { c_max_channels }
		sample_rate_min: if info.sample_rate > 0 { info.sample_rate } else { 8000 }
		sample_rate_max: if info.sample_rate > 0 { info.sample_rate } else { 192000 }
	}
}

// win_channel_map returns map of WAVEFORMATEXTENSIBLE channel `mask`, or the standard map if `mask` is `0`.
fn win_channel_map(mask u32, channels int) ChannelMap {
	m := default_channel_map(channels)
	if mask == u32(0) || channels == 1 {
		return m
	}
	// speaker bits are in the order of `ChannelPosition` from `front_left`
	i := 0
	for bit in 0..c_win_speaker_bits {
		if i >= channels || i >= c_max_channels {
			break
		}
		if mask & (u32(1) << u32(bit)) != u32(0) {
			m.positions[i] = ChannelPosition(int(ChannelPosition.front_left) + bit)
			i++
		}
	}
	for j := i; j < channels && j < c_max_channels; j++ {
		m.positions[j] = ChannelPosition(int(ChannelPosition.aux_0) + (j - i) % 32)
	}
	return m
}
