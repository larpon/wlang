// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import dl
$import mem
$import async.atomic

winmm_kernel32 :: $system_library 'kernel32'

// The backend loads winmm.dll at run time and calls its functions through the following C casts of `dl.sym` pointers.
// Any letters after `w_winmm_` are the parameter types. `v` is none, `p` pointer, `u` unsigned and `z` `usize`.

// NOTE: C backend calls `dlsym` pointers via casts. VM and `jit` call them with libffi.
$if @backend.c {
	$c winmm_kernel32 {
		#define WIN32_LEAN_AND_MEAN
		#include <windows.h>
		#define w_winmm_v(f) (((UINT (WINAPI *)(void))(f))())
		#define w_winmm_p(f, a) (((UINT (WINAPI *)(void *))(f))(a))
		#define w_winmm_ppu(f, a, b, c) (((UINT (WINAPI *)(void *, void *, UINT))(f))(a, b, c))
		#define w_winmm_zpu(f, a, b, c) (((UINT (WINAPI *)(UINT_PTR, void *, UINT))(f))(a, b, c))
		#define w_winmm_pupzzu(f, a, b, c, d, e, g) (((UINT (WINAPI *)(void *, UINT, void *, DWORD_PTR, DWORD_PTR, DWORD))(f))(a, b, c, d, e, g))
		$flag .ld -lkernel32
	}

	fn winmm_v(f &void) u32 $foreign winmm_kernel32 'w_winmm_v'

	fn winmm_p(f &void, a &void) u32 $foreign winmm_kernel32 'w_winmm_p'

	fn winmm_ppu(f &void, a &void, b &void, c u32) u32 $foreign winmm_kernel32 'w_winmm_ppu'

	fn winmm_zpu(f &void, a usize, b &void, c u32) u32 $foreign winmm_kernel32 'w_winmm_zpu'

	fn winmm_pupzzu(f &void, a &void, b u32, c &void, d usize, e usize, g u32) u32 $foreign winmm_kernel32 'w_winmm_pupzzu'
} $else {
	fn winmm_v(f &void) u32 {
		return u32(c_call(f))
	}

	fn winmm_p(f &void, a &void) u32 {
		return u32(c_call(f, c_ptr(a)))
	}

	fn winmm_ppu(f &void, a &void, b &void, c u32) u32 {
		return u32(c_call(f, c_ptr(a), c_ptr(b), u64(c)))
	}

	fn winmm_zpu(f &void, a usize, b &void, c u32) u32 {
		return u32(c_call(f, u64(a), c_ptr(b), u64(c)))
	}

	fn winmm_pupzzu(f &void, a &void, b u32, c &void, d usize, e usize, g u32) u32 {
		return u32(c_call(f, c_ptr(a), u64(b), c_ptr(c), u64(d), u64(e), u64(g)))
	}
}

fn CreateEventW(attributes &void, manual_reset int, initial_state int, name &u16) &void $foreign winmm_kernel32
fn SetEvent(event &void) int $foreign winmm_kernel32
fn WaitForSingleObject(handle &void, milliseconds u32) u32 $foreign winmm_kernel32
fn CloseHandle(handle &void) int $foreign winmm_kernel32

c_winmm_mapper :: u32(0xFFFFFFFF) // default device `WAVE_MAPPER`
c_winmm_callback_event :: u32(0x50000) // `CALLBACK_EVENT`
c_winmm_header_done :: u32(0x01) // `WHDR_DONE`
c_winmm_header_in_queue :: u32(0x10) // `WHDR_INQUEUE`
c_winmm_format_pcm :: u16(1) // `WAVE_FORMAT_PCM`
c_winmm_format_extensible :: u16(0xFFFE) // `WAVE_FORMAT_EXTENSIBLE`
c_winmm_out_caps_size :: u32(84) // bytes of `WAVEOUTCAPSW`
c_winmm_in_caps_size :: u32(80) // bytes of `WAVEINCAPSW`
c_winmm_min_period_us :: 20000 // shortest period
c_winmm_min_periods :: 4 // fewest headers of a device
c_winmm_subtype_tail :: [14]u8{
	// `KSDATAFORMAT_SUBTYPE_*` after the 16 bit tag
	0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71,
}

// WinMMLib contains the fns of winmm.dll.
struct WinMMLib {
	library              &void
	out_get_num_devs     &void
	out_get_dev_caps     &void
	out_open             &void
	out_close            &void
	out_reset            &void
	out_prepare_header   &void
	out_unprepare_header &void
	out_write            &void
	in_get_num_devs      &void
	in_get_dev_caps      &void
	in_open              &void
	in_close             &void
	in_reset             &void
	in_start             &void
	in_prepare_header    &void
	in_unprepare_header  &void
	in_add_buffer        &void
}

// WinMMCaps is `WAVEOUTCAPSW`. Without `support`, it is `WAVEINCAPSW`.
struct WinMMCaps {
	manufacturer_id u16
	product_id      u16
	driver_version  u32
	name            [32]u16
	formats         u32
	channels        u16
	reserved        u16
	support         u32
}

// WinMMFormat is `WAVEFORMATEXTENSIBLE`.
struct WinMMFormat {
	format_tag        u16
	channels          u16
	samples_per_sec   u32
	avg_bytes_per_sec u32
	block_align       u16
	bits_per_sample   u16
	extra_size        u16
	valid_bits        u16
	channel_mask      u32
	sub_format        [16]u8
}

// WinMMHeader is `WAVEHDR`.
struct WinMMHeader {
	data           &u8
	buffer_length  u32
	bytes_recorded u32
	user           usize
	flags          u32
	loops          u32
	next           &void
	reserved       usize
}

// WinMMStream is an open waveOut or waveIn device with one header for each period.
struct WinMMStream {
	handle          &void
	event           &void
	headers         []WinMMHeader
	samples         []u8
	period_bytes    int
	pcm_frame_bytes int
	next_header     int
	wait_ms         u32
	is_capture      bool
}

// WinMMDevice is the state of a WinMM device.
struct WinMMDevice {
	playback &WinMMStream
	capture  &WinMMStream
}

// winmm_backend returns vtable of the WinMM backend. Its waveOut and waveIn headers signal an event.
fn winmm_backend() BackendVTable {
	return BackendVTable{
		kind:            .winmm
		name:            'winmm'
		context_init_:   winmm_context_init
		context_uninit_: fn(ctx &Context) {
			lib :: &WinMMLib(ctx.backend_data)
			dl.close(lib.library)
			ctx.allocator.free(lib)
		}
		enumerate_:      winmm_enumerate
		device_init_:    fn(d &Device) string {
			if d.device_type == .loopback {
				return 'loopback devices need WASAPI'
			}
			wd := &WinMMDevice{
				playback:   nil
				capture:    nil
				@allocator: d.context.allocator
			}
			d.backend_data = wd
			if d.device_type.is_playback() {
				wd.playback = winmm_open_stream(d, &d.playback, d.config.playback, false) or {
					winmm_device_uninit(d)
					return err.msg()
				}
			}
			if d.device_type.is_capture() {
				wd.capture = winmm_open_stream(d, &d.capture, d.config.capture, true) or {
					winmm_device_uninit(d)
					return err.msg()
				}
			}
			return ''
		}
		device_uninit_:  winmm_device_uninit
		device_start_:   fn(d &Device) string {
			lib :: &WinMMLib(d.context.backend_data)
			wd :: &WinMMDevice(d.backend_data)
			if wd.playback != nil {
				wd.playback.next_header = 0
			}
			st :: wd.capture
			if st != nil {
				// all headers wait for samples
				winmm_p(lib.in_reset, st.handle)
				st.next_header = 0
				for i in 0..st.headers.len {
					header := &st.headers[i]
					header.flags &= ~c_winmm_header_done
					header.bytes_recorded = 0
					if winmm_ppu(lib.in_add_buffer, st.handle, header, u32($sizeof(WinMMHeader))) != 0 {
						return 'waveInAddBuffer failed'
					}
				}
				if winmm_p(lib.in_start, st.handle) != 0 {
					return 'waveInStart failed'
				}
			}
			return ''
		}
		device_stop_:    fn(d &Device) string {
			lib :: &WinMMLib(d.context.backend_data)
			wd :: &WinMMDevice(d.backend_data)
			if wd.playback != nil {
				winmm_p(lib.out_reset, wd.playback.handle)
				SetEvent(wd.playback.event)
			}
			if wd.capture != nil {
				winmm_p(lib.in_reset, wd.capture.handle)
				SetEvent(wd.capture.event)
			}
			return ''
		}
		write_:          winmm_write
		read_:           winmm_read
	}
}

fn winmm_context_init(ctx &Context) string {
	library :: dl.open('winmm.dll', dl.c_rtld_now)
	if library == nil {
		return 'winmm.dll could not be loaded'
	}
	lib := &WinMMLib{
		library:              library
		out_get_num_devs:     dl.sym(library, 'waveOutGetNumDevs')
		out_get_dev_caps:     dl.sym(library, 'waveOutGetDevCapsW')
		out_open:             dl.sym(library, 'waveOutOpen')
		out_close:            dl.sym(library, 'waveOutClose')
		out_reset:            dl.sym(library, 'waveOutReset')
		out_prepare_header:   dl.sym(library, 'waveOutPrepareHeader')
		out_unprepare_header: dl.sym(library, 'waveOutUnprepareHeader')
		out_write:            dl.sym(library, 'waveOutWrite')
		in_get_num_devs:      dl.sym(library, 'waveInGetNumDevs')
		in_get_dev_caps:      dl.sym(library, 'waveInGetDevCapsW')
		in_open:              dl.sym(library, 'waveInOpen')
		in_close:             dl.sym(library, 'waveInClose')
		in_reset:             dl.sym(library, 'waveInReset')
		in_start:             dl.sym(library, 'waveInStart')
		in_prepare_header:    dl.sym(library, 'waveInPrepareHeader')
		in_unprepare_header:  dl.sym(library, 'waveInUnprepareHeader')
		in_add_buffer:        dl.sym(library, 'waveInAddBuffer')
		@allocator:           ctx.allocator
	}
	if lib.out_get_num_devs == nil || lib.out_get_dev_caps == nil || lib.out_open == nil || lib.out_close == nil
		|| lib.out_reset == nil || lib.out_prepare_header == nil || lib.out_unprepare_header == nil || lib.out_write == nil
		|| lib.in_get_num_devs == nil || lib.in_get_dev_caps == nil || lib.in_open == nil || lib.in_close == nil
		|| lib.in_reset == nil || lib.in_start == nil || lib.in_prepare_header == nil || lib.in_unprepare_header == nil
		|| lib.in_add_buffer == nil {
		dl.close(library)
		ctx.allocator.free(lib)
		return 'winmm.dll misses waveOut or waveIn functions'
	}
	ctx.backend_data = lib
	return ''
}

// winmm_enumerate enumerates wave mapper as the default device and then the devices by index.
fn winmm_enumerate(ctx &Context, device_type DeviceType, out &[]DeviceInfo) {
	lib :: &WinMMLib(ctx.backend_data)
	is_capture :: device_type == .capture
	count :: if is_capture { winmm_v(lib.in_get_num_devs) } else { winmm_v(lib.out_get_num_devs) }
	for index := -1; index < int(count); index++ {
		caps := WinMMCaps{}
		device_id :: if index < 0 { usize(c_winmm_mapper) } else { usize(index) }
		result :: if is_capture {
			winmm_zpu(lib.in_get_dev_caps, device_id, &caps, c_winmm_in_caps_size)
		} else {
			winmm_zpu(lib.out_get_dev_caps, device_id, &caps, c_winmm_out_caps_size)
		}
		if result != 0 {
			continue
		}
		name_len := 0
		for name_len < 32 && caps.name[name_len] != u16(0) {
			name_len++
		}
		out << DeviceInfo{
			id:              if index < 0 { '' } else { index.str(out.allocator) }
			name:            string_from_wide2(&caps.name[0], name_len, out.allocator)
			is_default:      index < 0
			device_type:     device_type
			format:          .s16
			channels_min:    1
			channels_max:    if caps.channels > 0 { int(caps.channels) } else { 2 }
			sample_rate_min: 8000
			sample_rate_max: 96000
		}
	}
}

fn winmm_make_format(format Format, channels int, sample_rate int) WinMMFormat {
	bits :: format.bytes() * 8
	block_align :: format.bytes() * channels
	fmt := WinMMFormat{
		format_tag:        c_winmm_format_extensible
		channels:          u16(channels)
		samples_per_sec:   u32(sample_rate)
		avg_bytes_per_sec: u32(block_align * sample_rate)
		block_align:       u16(block_align)
		bits_per_sample:   u16(bits)
		extra_size:        22
		valid_bits:        u16(bits)
		channel_mask:      0
	}
	if channels <= 2 && bits <= 16 {
		fmt.format_tag = c_winmm_format_pcm
		fmt.extra_size = 0
	}
	fmt.sub_format[0] = if format == .f32 { u8(3) } else { u8(1) }
	for i in 0..14 {
		fmt.sub_format[i + 2] = c_winmm_subtype_tail[i]
	}
	return fmt
}

// winmm_open_stream opens the waveOut or waveIn device of `cfg` with prepared headers and sets
// internal format of `s`. Unknown format and a format not supported by the device become `s16`.
fn winmm_open_stream(d &Device, s &DeviceStream, cfg DeviceStreamConfig, is_capture bool) !&WinMMStream {
	lib :: &WinMMLib(d.context.backend_data)
	alloc :: d.context.allocator
	device_id :: if cfg.device_id == '' { c_winmm_mapper } else { u32(cfg.device_id.int()) }
	channels :: if cfg.channels > 0 { cfg.channels } else { 2 }
	sample_rate :: if d.config.sample_rate > 0 { d.config.sample_rate } else { c_default_sample_rate }
	format := if cfg.format == .unknown { Format.s16 } else { cfg.format }
	event :: CreateEventW(nil, 0, 0, nil)
	handle := &void(nil)
	result := u32(0)
	for {
		fmt := winmm_make_format(format, channels, sample_rate)
		result = if is_capture {
			winmm_pupzzu(lib.in_open, &handle, device_id, &fmt, usize(event), 0, c_winmm_callback_event)
		} else {
			winmm_pupzzu(lib.out_open, &handle, device_id, &fmt, usize(event), 0, c_winmm_callback_event)
		}
		if result == 0 || format == .s16 {
			break
		}
		format = .s16
	}
	if result != 0 {
		CloseHandle(event)
		fn_name :: if is_capture { 'waveInOpen' } else { 'waveOutOpen' }
		return error('${fn_name} failed (${result})'@(context.temp_allocator))
	}
	period_us :: if win_period_us(d) > c_winmm_min_period_us { win_period_us(d) } else { c_winmm_min_period_us }
	periods :: if d.config.periods > c_winmm_min_periods { d.config.periods } else { c_winmm_min_periods }
	period_pcm_frames :: int(i64(sample_rate) * i64(period_us) / 1000000)
	bytes_per_pcm_frame :: pcm_frame_bytes(format, channels)
	st := &WinMMStream{
		handle:          handle
		event:           event
		headers:         []WinMMHeader{len: periods, @allocator: alloc}
		samples:         []u8{len: periods * period_pcm_frames * bytes_per_pcm_frame, @allocator: alloc}
		period_bytes:    period_pcm_frames * bytes_per_pcm_frame
		pcm_frame_bytes: bytes_per_pcm_frame
		wait_ms:         u32(period_us / 500 + 10)
		is_capture:      is_capture
		@allocator:      alloc
	}
	for i in 0..periods {
		header := &st.headers[i]
		header.data = &st.samples[i * st.period_bytes]
		header.buffer_length = u32(st.period_bytes)
		prepared :: if is_capture {
			winmm_ppu(lib.in_prepare_header, handle, header, u32($sizeof(WinMMHeader)))
		} else {
			winmm_ppu(lib.out_prepare_header, handle, header, u32($sizeof(WinMMHeader)))
		}
		if prepared != 0 {
			winmm_close_stream(lib, st, alloc)
			return error('preparing a wave header failed')
		}
	}
	caps := WinMMCaps{}
	caps_result :: if is_capture {
		winmm_zpu(lib.in_get_dev_caps, usize(device_id), &caps, c_winmm_in_caps_size)
	} else {
		winmm_zpu(lib.out_get_dev_caps, usize(device_id), &caps, c_winmm_out_caps_size)
	}
	name_len := 0
	for caps_result == 0 && name_len < 32 && caps.name[name_len] != u16(0) {
		name_len++
	}
	s.internal_format = format
	s.internal_channels = channels
	s.internal_sample_rate = sample_rate
	s.internal_channel_map = default_channel_map(channels)
	s.internal_period_pcm_frames = period_pcm_frames
	s.internal_periods = periods
	s.name = string_from_wide2(&caps.name[0], name_len, alloc)
	return st
}

fn winmm_close_stream(lib &WinMMLib, st &WinMMStream, alloc mem.Allocator) {
	if st.is_capture {
		winmm_p(lib.in_reset, st.handle)
	} else {
		winmm_p(lib.out_reset, st.handle)
	}
	for i in 0..st.headers.len {
		header := &st.headers[i]
		if st.is_capture {
			winmm_ppu(lib.in_unprepare_header, st.handle, header, u32($sizeof(WinMMHeader)))
		} else {
			winmm_ppu(lib.out_unprepare_header, st.handle, header, u32($sizeof(WinMMHeader)))
		}
	}
	if st.is_capture {
		winmm_p(lib.in_close, st.handle)
	} else {
		winmm_p(lib.out_close, st.handle)
	}
	CloseHandle(st.event)
	st.headers.free()
	st.samples.free()
	alloc.free(st)
}

fn winmm_device_uninit(d &Device) {
	lib :: &WinMMLib(d.context.backend_data)
	wd :: &WinMMDevice(d.backend_data)
	alloc :: d.context.allocator
	if wd.playback != nil {
		winmm_close_stream(lib, wd.playback, alloc)
	}
	if wd.capture != nil {
		winmm_close_stream(lib, wd.capture, alloc)
	}
	win_free_names(d)
	alloc.free(wd)
}

// winmm_write writes `pcm_frames` frames into the next header and queues the header.
// winmm_write returns `pcm_frames`, or `-1` on error.
fn winmm_write(d &Device, src &void, pcm_frames int) int {
	lib :: &WinMMLib(d.context.backend_data)
	st := (&WinMMDevice(d.backend_data)).playback
	header := &st.headers[st.next_header]
	for header.flags & c_winmm_header_in_queue != 0 {
		if atomic.load_u32(&d.running) == 0 {
			return pcm_frames
		}
		WaitForSingleObject(st.event, st.wait_ms)
	}
	bytes :: pcm_frames * st.pcm_frame_bytes
	mem.memcpy(header.data, src, isize(bytes))
	header.buffer_length = u32(bytes)
	header.flags &= ~c_winmm_header_done
	if winmm_ppu(lib.out_write, st.handle, header, u32($sizeof(WinMMHeader))) != 0 {
		return -1
	}
	st.next_header = (st.next_header + 1) % st.headers.len
	return pcm_frames
}

// winmm_read reads the next header and queues header again.
// winmm_read returns frames read or `-1` on error.
fn winmm_read(d &Device, dst &void, pcm_frames int) int {
	lib :: &WinMMLib(d.context.backend_data)
	st := (&WinMMDevice(d.backend_data)).capture
	header := &st.headers[st.next_header]
	for header.flags & c_winmm_header_done == 0 {
		if atomic.load_u32(&d.running) == 0 {
			return 0
		}
		WaitForSingleObject(st.event, st.wait_ms)
	}
	if atomic.load_u32(&d.running) == 0 {
		return 0
	}
	recorded :: int(header.bytes_recorded) / st.pcm_frame_bytes
	count :: if recorded < pcm_frames { recorded } else { pcm_frames }
	mem.memcpy(dst, header.data, isize(count * st.pcm_frame_bytes))
	header.flags &= ~c_winmm_header_done
	header.bytes_recorded = 0
	if winmm_ppu(lib.in_add_buffer, st.handle, header, u32($sizeof(WinMMHeader))) != 0 {
		return -1
	}
	st.next_header = (st.next_header + 1) % st.headers.len
	return count
}
