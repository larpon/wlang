// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import dl

// The backend loads libsndio at run time and use calls via C casts of `dlsym` pointers below.
// NOTE: Letters after `w_sndio_` are return and parameter types. `i` is int, `p` pointer, `u` size_t or unsigned and `v` void.

sndio_c :: $system_library 'libc'
// NOTE: C backend call these `dlsym` pointers via casts. VM and `jit` call them with libffi...
$if @backend.c {
	$c sndio_c {
		#include <stddef.h>
		#define w_sndio_ppui(f, a, b, c) (((void* (*)(void*, unsigned int, int))(f))(a, b, c))
		#define w_sndio_ip(f, a) (((int (*)(void*))(f))(a))
		#define w_sndio_ipp(f, a, b) (((int (*)(void*, void*))(f))(a, b))
		#define w_sndio_uppu(f, a, b, c) (((size_t (*)(void*, void*, size_t))(f))(a, b, c))
		#define w_sndio_vp(f, a) (((void (*)(void*))(f))(a))
	}

	fn sndio_ppui(f &void, a &void, b u32, c int) &void $foreign sndio_c 'w_sndio_ppui'

	fn sndio_ip(f &void, a &void) int $foreign sndio_c 'w_sndio_ip'

	fn sndio_ipp(f &void, a &void, b &void) int $foreign sndio_c 'w_sndio_ipp'

	fn sndio_uppu(f &void, a &void, b &void, c usize) usize $foreign sndio_c 'w_sndio_uppu'

	fn sndio_vp(f &void, a &void) $foreign sndio_c 'w_sndio_vp'
} $else {
	fn sndio_ppui(f &void, a &void, b u32, c int) &void {
		return &void(c_call(f, c_ptr(a), u64(b), c_arg(c)))
	}

	fn sndio_ip(f &void, a &void) int {
		return c_int(c_call(f, c_ptr(a)))
	}

	fn sndio_ipp(f &void, a &void, b &void) int {
		return c_int(c_call(f, c_ptr(a), c_ptr(b)))
	}

	fn sndio_uppu(f &void, a &void, b &void, c usize) usize {
		return usize(c_call(f, c_ptr(a), c_ptr(b), u64(c)))
	}

	fn sndio_vp(f &void, a &void) {
		c_call(f, c_ptr(a))
	}
}

c_sndio_play :: 1 // SIO_PLAY
c_sndio_rec :: 2 // SIO_REC
c_sndio_default_device :: 'default' // SIO_DEVANY

// SndioPar is the C `struct sio_par`.
struct SndioPar {
	bits     u32
	bps      u32
	sig      u32
	le       u32
	msb      u32
	rchan    u32
	pchan    u32
	rate     u32
	bufsz    u32
	xrun     u32
	round    u32
	appbufsz u32
	pad      [3]int
	magic    u32
}

struct SndioLib {
	handle  &void = nil
	missing string // first symbol not found
	open    &void = nil
	close   &void = nil
	initpar &void = nil
	setpar  &void = nil
	getpar  &void = nil
	start   &void = nil
	stop    &void = nil
	write   &void = nil
	read    &void = nil
	eof     &void = nil
}

// SndioDevice is the state of a sndio device.
struct SndioDevice {
	playback   &void = nil
	capture    &void = nil
	is_started bool
}

// sndio_backend returns vtable of the sndio backend. It loads libsndio at run time and blocks in reads and writes.
fn sndio_backend() BackendVTable {
	return BackendVTable{
		kind:            .sndio
		name:            'sndio'
		context_init_:   sndio_context_init
		context_uninit_: sndio_context_uninit
		enumerate_:      sndio_enumerate
		device_init_:    sndio_device_init
		device_uninit_:  sndio_device_uninit
		device_start_:   sndio_device_start
		write_:          sndio_write
		read_:           sndio_read
	}
}

fn sndio_sym(lib &SndioLib, name string) &void {
	p :: dl.sym(lib.handle, name)
	if p == nil && lib.missing == '' {
		lib.missing = name
	}
	return p
}

fn sndio_context_init(ctx &Context) string {
	handle := dl.open('libsndio.so', dl.c_rtld_now)
	if handle == nil {
		handle = dl.open('libsndio.so.7', dl.c_rtld_now)
	}
	if handle == nil {
		return 'libsndio.so not found'
	}
	lib := &SndioLib{
		handle:     handle
		@allocator: ctx.allocator
	}
	lib.open = sndio_sym(lib, 'sio_open')
	lib.close = sndio_sym(lib, 'sio_close')
	lib.initpar = sndio_sym(lib, 'sio_initpar')
	lib.setpar = sndio_sym(lib, 'sio_setpar')
	lib.getpar = sndio_sym(lib, 'sio_getpar')
	lib.start = sndio_sym(lib, 'sio_start')
	lib.stop = sndio_sym(lib, 'sio_stop')
	lib.write = sndio_sym(lib, 'sio_write')
	lib.read = sndio_sym(lib, 'sio_read')
	lib.eof = sndio_sym(lib, 'sio_eof')
	if lib.missing != '' {
		msg :: 'libsndio has no `${lib.missing}`'@(context.temp_allocator)
		dl.close(handle)
		ctx.allocator.free(lib)
		return msg
	}
	ctx.backend_data = lib
	return ''
}

fn sndio_context_uninit(ctx &Context) {
	lib := &SndioLib(ctx.backend_data)
	dl.close(lib.handle)
	ctx.allocator.free(lib)
}

fn sndio_enumerate(ctx &Context, device_type DeviceType, out &[]DeviceInfo) {
	out << DeviceInfo{
		id:          c_sndio_default_device
		name:        'Default sndio device'
		is_default:  true
		device_type: device_type
	}
}

fn sndio_device_init(d &Device) string {
	lib :: &SndioLib(d.context.backend_data)
	sd := &SndioDevice{
		@allocator: d.context.allocator
	}
	d.backend_data = sd
	if d.device_type.is_playback() {
		msg :: sndio_open_stream(d, lib, &d.playback, d.config.playback, true)
		if msg != '' {
			sndio_device_uninit(d)
			return msg
		}
	}
	if d.device_type.is_capture() {
		msg :: sndio_open_stream(d, lib, &d.capture, d.config.capture, false)
		if msg != '' {
			sndio_device_uninit(d)
			return msg
		}
	}
	return ''
}

// sndio_open_stream opens and configures the handle of one direction.
// sndio_open_stream returns an error message, or an empty string on success.
fn sndio_open_stream(d &Device, lib &SndioLib, s &DeviceStream, stream_cfg DeviceStreamConfig, is_playback bool) string {
	sd := &SndioDevice(d.backend_data)
	cfg :: d.config
	name :: if stream_cfg.device_id != '' {
		stream_cfg.device_id.clone(context.temp_allocator)
	} else {
		c_sndio_default_device
	}
	hdl :: sndio_ppui(lib.open, &void(name.str), u32(if is_playback { c_sndio_play } else { c_sndio_rec }), 0)
	if hdl == nil {
		return 'sio_open `${name}` failed'@(context.temp_allocator)
	}
	if is_playback {
		sd.playback = hdl
	} else {
		sd.capture = hdl
	}
	par := SndioPar{}
	sndio_vp(lib.initpar, &par)
	// sndio use integer formats only
	bits :: match stream_cfg.format {
		.u8 { 8 }
		.s24 { 24 }
		.s32 { 32 }
		else { 16 }
	}
	par.bits = u32(bits)
	par.bps = u32(if bits == 24 { 3 } else { bits / 8 })
	par.sig = u32(if bits == 8 { 0 } else { 1 })
	par.le = 1
	par.msb = 1
	channels :: u32(if stream_cfg.channels > 0 { stream_cfg.channels } else { c_default_channels })
	if is_playback {
		par.pchan = channels
	} else {
		par.rchan = channels
	}
	par.rate = u32(if cfg.sample_rate > 0 { cfg.sample_rate } else { c_default_sample_rate })
	periods :: if cfg.periods > 0 { cfg.periods } else { c_default_periods }
	period := if cfg.period_pcm_frames > 0 {
		if cfg.sample_rate > 0 {
			cfg.period_pcm_frames * int(par.rate) / cfg.sample_rate
		} else {
			cfg.period_pcm_frames
		}
	} else {
		int(par.rate) * (if cfg.period_ms > 0 { cfg.period_ms } else { c_default_period_ms }) / 1000
	}
	par.round = u32(period)
	par.appbufsz = u32(period * periods)
	if sndio_ipp(lib.setpar, hdl, &par) == 0 || sndio_ipp(lib.getpar, hdl, &par) == 0 {
		return 'sio_setpar failed'
	}
	format :: if par.bits == 8 && par.bps == 1 && par.sig == 0 {
		Format.u8
	} else if par.bits == 16 && par.bps == 2 && par.sig == 1 && par.le == 1 {
		Format.s16
	} else if par.bits == 24 && par.bps == 3 && par.sig == 1 && par.le == 1 {
		Format.s24
	} else if par.bits == 32 && par.bps == 4 && par.sig == 1 && par.le == 1 {
		Format.s32
	} else {
		Format.unknown
	}
	if format == .unknown {
		return 'the device has no supported sample format'
	}
	period = if par.round > 0 { int(par.round) } else { period }
	s.internal_format = format
	s.internal_channels = int(if is_playback { par.pchan } else { par.rchan })
	s.internal_sample_rate = int(par.rate)
	s.internal_period_pcm_frames = period
	s.internal_periods = if par.bufsz >= par.round && par.round > 0 { int(par.bufsz / par.round) } else { periods }
	s.name = if stream_cfg.device_id != '' { stream_cfg.device_id } else { c_sndio_default_device }
	return ''
}

fn sndio_device_uninit(d &Device) {
	lib :: &SndioLib(d.context.backend_data)
	sd := &SndioDevice(d.backend_data)
	for hdl in [2]&void{sd.playback, sd.capture} {
		if hdl != nil {
			sndio_vp(lib.close, hdl)
		}
	}
	d.context.allocator.free(sd)
	d.backend_data = nil
}

// sndio_device_start starts the handles.
// NOTE: handles are NOT thread safe. Blocking reads/writes are guaranteed to return within a period
// Calling sndio_device_start again stops any previous handles...
fn sndio_device_start(d &Device) string {
	lib :: &SndioLib(d.context.backend_data)
	sd := &SndioDevice(d.backend_data)
	for hdl in [2]&void{sd.playback, sd.capture} {
		if hdl != nil {
			if sd.is_started {
				sndio_ip(lib.stop, hdl)
			}
			if sndio_ip(lib.start, hdl) == 0 {
				return 'sio_start failed'
			}
		}
	}
	sd.is_started = true
	return ''
}

// sndio_transfer writes or reads `bytes` bytes and returns `0`, or `-1` on error.
fn sndio_transfer(lib &SndioLib, hdl &void, buffer &void, bytes int, is_playback bool) int {
	done := 0
	for done < bytes {
		n :: sndio_uppu(if is_playback { lib.write } else { lib.read }, hdl, &u8(buffer) + isize(done), usize(bytes - done))
		if n == 0 && sndio_ip(lib.eof, hdl) != 0 {
			return -1
		}
		done += int(n)
	}
	return 0
}

fn sndio_write(d &Device, src &void, pcm_frames int) int {
	s :: &d.playback
	if sndio_transfer(&SndioLib(d.context.backend_data), (&SndioDevice(d.backend_data)).playback, src, pcm_frames * pcm_frame_bytes(s.internal_format, s.internal_channels), true) < 0 {
		return -1
	}
	return pcm_frames
}

fn sndio_read(d &Device, dst &void, pcm_frames int) int {
	s :: &d.capture
	if sndio_transfer(&SndioLib(d.context.backend_data), (&SndioDevice(d.backend_data)).capture, dst, pcm_frames * pcm_frame_bytes(s.internal_format, s.internal_channels), false) < 0 {
		return -1
	}
	return pcm_frames
}
