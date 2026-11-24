// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import dl
$import mem

// libpulse(-simple) streams frames. libpulse locate the server + device and finds default format.
// Both are loaded at run time and called via these C casts of `dlsym` pointers.
// NOTE: letters after `w_pulse_` are the return and parameter types. `i` is int, `p` pointer, `u` size_t and `v` void.

pulse_c :: $system_library 'libc'
// NOTE: C backend call these `dlsym` pointers via casts. VM and `jit` call them with libffi...
$if @backend.c {
	$c pulse_c {
		#include <stddef.h>
		#define w_pulse_p(f) (((void* (*)(void))(f))())
		#define w_pulse_pp(f, a) (((void* (*)(void*))(f))(a))
		#define w_pulse_ppp(f, a, b) (((void* (*)(void*, void*))(f))(a, b))
		#define w_pulse_pppp(f, a, b, c) (((void* (*)(void*, void*, void*))(f))(a, b, c))
		#define w_pulse_pi(f, a) (((void* (*)(int))(f))(a))
		#define w_pulse_ip(f, a) (((int (*)(void*))(f))(a))
		#define w_pulse_ipp(f, a, b) (((int (*)(void*, void*))(f))(a, b))
		#define w_pulse_ipip(f, a, b, c) (((int (*)(void*, int, void*))(f))(a, b, c))
		#define w_pulse_ippip(f, a, b, c, d) (((int (*)(void*, void*, int, void*))(f))(a, b, c, d))
		#define w_pulse_ippup(f, a, b, c, d) (((int (*)(void*, void*, size_t, void*))(f))(a, b, c, d))
		#define w_pulse_vp(f, a) (((void (*)(void*))(f))(a))
		#define w_pulse_simple_new(f, a, b, c, d, e, g, h, i, j) (((void* (*)(void*, void*, int, void*, void*, void*, void*, void*, void*))(f))(a, b, c, d, e, g, h, i, j))
	}

	fn pulse_p(f &void) &void $foreign pulse_c 'w_pulse_p'

	fn pulse_pp(f &void, a &void) &void $foreign pulse_c 'w_pulse_pp'

	fn pulse_ppp(f &void, a &void, b &void) &void $foreign pulse_c 'w_pulse_ppp'

	fn pulse_pppp(f &void, a &void, b &void, c &void) &void $foreign pulse_c 'w_pulse_pppp'

	fn pulse_pi(f &void, a int) &void $foreign pulse_c 'w_pulse_pi'

	fn pulse_ip(f &void, a &void) int $foreign pulse_c 'w_pulse_ip'

	fn pulse_ipp(f &void, a &void, b &void) int $foreign pulse_c 'w_pulse_ipp'

	fn pulse_ipip(f &void, a &void, b int, c &void) int $foreign pulse_c 'w_pulse_ipip'

	fn pulse_ippip(f &void, a &void, b &void, c int, d &void) int $foreign pulse_c 'w_pulse_ippip'

	fn pulse_ippup(f &void, a &void, b &void, c usize, d &void) int $foreign pulse_c 'w_pulse_ippup'

	fn pulse_vp(f &void, a &void) $foreign pulse_c 'w_pulse_vp'

	fn pulse_simple_new_call(f &void, server &void, name &void, dir int, dev &void, stream_name &void, spec &void, channel_map &void, attr &void, error &void) &void $foreign pulse_c 'w_pulse_simple_new'
} $else {
	fn pulse_p(f &void) &void {
		return &void(c_call(f))
	}

	fn pulse_pp(f &void, a &void) &void {
		return &void(c_call(f, c_ptr(a)))
	}

	fn pulse_ppp(f &void, a &void, b &void) &void {
		return &void(c_call(f, c_ptr(a), c_ptr(b)))
	}

	fn pulse_pppp(f &void, a &void, b &void, c &void) &void {
		return &void(c_call(f, c_ptr(a), c_ptr(b), c_ptr(c)))
	}

	fn pulse_pi(f &void, a int) &void {
		return &void(c_call(f, c_arg(a)))
	}

	fn pulse_ip(f &void, a &void) int {
		return c_int(c_call(f, c_ptr(a)))
	}

	fn pulse_ipp(f &void, a &void, b &void) int {
		return c_int(c_call(f, c_ptr(a), c_ptr(b)))
	}

	fn pulse_ipip(f &void, a &void, b int, c &void) int {
		return c_int(c_call(f, c_ptr(a), c_arg(b), c_ptr(c)))
	}

	fn pulse_ippip(f &void, a &void, b &void, c int, d &void) int {
		return c_int(c_call(f, c_ptr(a), c_ptr(b), c_arg(c), c_ptr(d)))
	}

	fn pulse_ippup(f &void, a &void, b &void, c usize, d &void) int {
		return c_int(c_call(f, c_ptr(a), c_ptr(b), u64(c), c_ptr(d)))
	}

	fn pulse_vp(f &void, a &void) {
		c_call(f, c_ptr(a))
	}

	fn pulse_simple_new_call(f &void, server &void, name &void, dir int, dev &void, stream_name &void, spec &void, channel_map &void, attr &void, error &void) &void {
		return &void(c_call(f, c_ptr(server), c_ptr(name), c_arg(dir), c_ptr(dev), c_ptr(stream_name), c_ptr(spec), c_ptr(channel_map), c_ptr(attr), c_ptr(error)))
	}
}

c_pulse_stream_playback :: 1 // PA_STREAM_PLAYBACK
c_pulse_stream_record :: 2 // PA_STREAM_RECORD
c_pulse_context_noautospawn :: 1 // PA_CONTEXT_NOAUTOSPAWN
c_pulse_context_ready :: 4 // PA_CONTEXT_READY
c_pulse_operation_running :: 0 // PA_OPERATION_RUNNING

// PulseSampleSpec is a C `pa_sample_spec`.
struct PulseSampleSpec {
	format   int
	rate     u32
	channels u8
}

// PulseBufferAttr is a C `pa_buffer_attr`.
// NOTE: field value == `0xffffffff` means server default
struct PulseBufferAttr {
	maxlength u32
	tlength   u32
	prebuf    u32
	minreq    u32
	fragsize  u32
}

// PulseDeviceInfo is the start of a C `pa_sink_info` and `pa_source_info`.
struct PulseDeviceInfo {
	name        &char
	index       u32
	description &char
	sample_spec PulseSampleSpec
}

// PulseServerInfo is the start of a C `pa_server_info`.
struct PulseServerInfo {
	user_name           &char
	host_name           &char
	server_version      &char
	server_name         &char
	sample_spec         PulseSampleSpec
	default_sink_name   &char
	default_source_name &char
}

// PulseLib is the loaded libpulse and libpulse-simple of a context.
struct PulseLib {
	simple_handle           &void = nil
	pulse_handle            &void = nil
	missing                 string // first symbol not found
	simple_new              &void = nil
	simple_free             &void = nil
	simple_write            &void = nil
	simple_read             &void = nil
	simple_flush            &void = nil
	strerror                &void = nil
	mainloop_new            &void = nil
	mainloop_free           &void = nil
	mainloop_get_api        &void = nil
	mainloop_iterate        &void = nil
	context_new             &void = nil
	context_unref           &void = nil
	context_connect         &void = nil
	context_disconnect      &void = nil
	context_get_state       &void = nil
	context_get_server_info &void = nil
	context_get_sink_list   &void = nil // `pa_context_get_sink_info_list`
	context_get_source_list &void = nil // `pa_context_get_source_info_list`
	operation_get_state     &void = nil
	operation_unref         &void = nil
	server_spec             PulseSampleSpec // default server format
}

// PulseConnection is a libpulse server connection
struct PulseConnection {
	mainloop &void = nil
	context  &void = nil
}

struct PulseQuery {
	lib          &PulseLib = nil
	device_type  DeviceType
	default_name string
	server_spec  PulseSampleSpec
	infos        []DeviceInfo
	alloc        mem.Allocator
}

// PulseDevice is the state of a PulseAudio device
struct PulseDevice {
	playback   &void = nil
	capture    &void = nil
	is_started bool
}

// pulseaudio_backend returns vtable of the PulseAudio backend.
fn pulseaudio_backend() BackendVTable {
	return BackendVTable{
		kind:            .pulseaudio
		name:            'pulseaudio'
		context_init_:   pulse_context_init
		context_uninit_: pulse_context_uninit
		enumerate_:      pulse_enumerate
		device_init_:    pulse_device_init
		device_uninit_:  pulse_device_uninit
		device_start_:   pulse_device_start
		write_:          pulse_write
		read_:           pulse_read
	}
}

fn pulse_sym(lib &PulseLib, handle &void, name string) &void {
	p :: dl.sym(handle, name)
	if p == nil && lib.missing == '' {
		lib.missing = name
	}
	return p
}

fn pulse_context_init(ctx &Context) string {
	simple_handle := dl.open('libpulse-simple.so.0', dl.c_rtld_now)
	if simple_handle == nil {
		simple_handle = dl.open('libpulse-simple.so', dl.c_rtld_now)
	}
	if simple_handle == nil {
		return 'libpulse-simple.so.0 not found'
	}
	pulse_handle := dl.open('libpulse.so.0', dl.c_rtld_now)
	if pulse_handle == nil {
		pulse_handle = dl.open('libpulse.so', dl.c_rtld_now)
	}
	if pulse_handle == nil {
		dl.close(simple_handle)
		return 'libpulse.so.0 not found'
	}
	lib := &PulseLib{
		simple_handle: simple_handle
		pulse_handle:  pulse_handle
		@allocator:    ctx.allocator
	}
	lib.simple_new = pulse_sym(lib, simple_handle, 'pa_simple_new')
	lib.simple_free = pulse_sym(lib, simple_handle, 'pa_simple_free')
	lib.simple_write = pulse_sym(lib, simple_handle, 'pa_simple_write')
	lib.simple_read = pulse_sym(lib, simple_handle, 'pa_simple_read')
	lib.simple_flush = pulse_sym(lib, simple_handle, 'pa_simple_flush')
	lib.strerror = pulse_sym(lib, pulse_handle, 'pa_strerror')
	lib.mainloop_new = pulse_sym(lib, pulse_handle, 'pa_mainloop_new')
	lib.mainloop_free = pulse_sym(lib, pulse_handle, 'pa_mainloop_free')
	lib.mainloop_get_api = pulse_sym(lib, pulse_handle, 'pa_mainloop_get_api')
	lib.mainloop_iterate = pulse_sym(lib, pulse_handle, 'pa_mainloop_iterate')
	lib.context_new = pulse_sym(lib, pulse_handle, 'pa_context_new')
	lib.context_unref = pulse_sym(lib, pulse_handle, 'pa_context_unref')
	lib.context_connect = pulse_sym(lib, pulse_handle, 'pa_context_connect')
	lib.context_disconnect = pulse_sym(lib, pulse_handle, 'pa_context_disconnect')
	lib.context_get_state = pulse_sym(lib, pulse_handle, 'pa_context_get_state')
	lib.context_get_server_info = pulse_sym(lib, pulse_handle, 'pa_context_get_server_info')
	lib.context_get_sink_list = pulse_sym(lib, pulse_handle, 'pa_context_get_sink_info_list')
	lib.context_get_source_list = pulse_sym(lib, pulse_handle, 'pa_context_get_source_info_list')
	lib.operation_get_state = pulse_sym(lib, pulse_handle, 'pa_operation_get_state')
	lib.operation_unref = pulse_sym(lib, pulse_handle, 'pa_operation_unref')
	msg := if lib.missing != '' { 'libpulse has no `${lib.missing}`'@(context.temp_allocator) } else { '' }
	if msg == '' {
		// server must run at this point since we need default formats of the devices
		conn := PulseConnection{}
		msg = pulse_connect(lib, ctx.app_name, &conn)
		if msg == '' {
			query := PulseQuery{
				lib:   lib
				alloc: context.temp_allocator
			}
			pulse_run(lib, &conn, pulse_pppp(lib.context_get_server_info, conn.context, &void(pulse_server_info_callback), &query))
			lib.server_spec = query.server_spec
			pulse_disconnect(lib, &conn)
		}
	}
	if msg != '' {
		dl.close(pulse_handle)
		dl.close(simple_handle)
		ctx.allocator.free(lib)
		return msg
	}
	ctx.backend_data = lib
	return ''
}

fn pulse_context_uninit(ctx &Context) {
	lib := &PulseLib(ctx.backend_data)
	dl.close(lib.pulse_handle)
	dl.close(lib.simple_handle)
	ctx.allocator.free(lib)
}

// pulse_connect connects `conn` to the server.
// pulse_connect returns an error message, or an empty string on success.
fn pulse_connect(lib &PulseLib, app_name string, conn &PulseConnection) string {
	conn.mainloop = pulse_p(lib.mainloop_new)
	if conn.mainloop == nil {
		return 'pa_mainloop_new failed'
	}
	name :: app_name.clone(context.temp_allocator)
	conn.context = pulse_ppp(lib.context_new, pulse_pp(lib.mainloop_get_api, conn.mainloop), &void(name.str))
	if conn.context == nil {
		pulse_vp(lib.mainloop_free, conn.mainloop)
		return 'pa_context_new failed'
	}
	if pulse_ippip(lib.context_connect, conn.context, nil, c_pulse_context_noautospawn, nil) >= 0 {
		for {
			state :: pulse_ip(lib.context_get_state, conn.context)
			if state == c_pulse_context_ready {
				return ''
			}
			// any state(s) *after* `ready` are failures
			if state > c_pulse_context_ready || pulse_ipip(lib.mainloop_iterate, conn.mainloop, 1, nil) < 0 {
				break
			}
		}
	}
	pulse_disconnect(lib, conn)
	return 'no PulseAudio server'
}

fn pulse_disconnect(lib &PulseLib, conn &PulseConnection) {
	pulse_vp(lib.context_disconnect, conn.context)
	pulse_vp(lib.context_unref, conn.context)
	pulse_vp(lib.mainloop_free, conn.mainloop)
}

// pulse_run runs the main loop of `conn` until operation `op` is done.
fn pulse_run(lib &PulseLib, conn &PulseConnection, op &void) {
	if op == nil {
		return
	}
	for pulse_ip(lib.operation_get_state, op) == c_pulse_operation_running {
		if pulse_ipip(lib.mainloop_iterate, conn.mainloop, 1, nil) < 0 {
			break
		}
	}
	pulse_vp(lib.operation_unref, op)
}

fn pulse_server_info_callback(pa_context &void, info &PulseServerInfo, userdata &void) {
	query := &PulseQuery(userdata)
	if info == nil {
		return
	}
	query.server_spec = info.sample_spec
	name :: if query.device_type.is_playback() { info.default_sink_name } else { info.default_source_name }
	if name != nil {
		query.default_name = cstring_to_wstring(&u8(name), query.alloc)
	}
}

fn pulse_device_info_callback(pa_context &void, info &PulseDeviceInfo, eol int, userdata &void) {
	query := &PulseQuery(userdata)
	if eol != 0 || info == nil {
		return
	}
	id :: cstring_to_wstring(&u8(info.name), query.alloc)
	query.infos << DeviceInfo{
		id:              id
		name:            if info.description != nil {
			cstring_to_wstring(&u8(info.description), query.alloc)
		} else {
			id
		}
		is_default:      id == query.default_name
		device_type:     query.device_type
		format:          pulse_to_format(info.sample_spec.format)
		channels_min:    1
		channels_max:    c_max_channels
		sample_rate_min: 1
		sample_rate_max: 384000
	}
}

fn pulse_enumerate(ctx &Context, device_type DeviceType, out &[]DeviceInfo) {
	lib :: &PulseLib(ctx.backend_data)
	conn := PulseConnection{}
	if pulse_connect(lib, ctx.app_name, &conn) == '' {
		query := PulseQuery{
			lib:         lib
			device_type: device_type
			infos:       []DeviceInfo{@allocator: context.temp_allocator}
			alloc:       out.allocator
		}
		pulse_run(lib, &conn, pulse_pppp(lib.context_get_server_info, conn.context, &void(pulse_server_info_callback), &query))
		list_fn :: if device_type.is_playback() { lib.context_get_sink_list } else { lib.context_get_source_list }
		pulse_run(lib, &conn, pulse_pppp(list_fn, conn.context, &void(pulse_device_info_callback), &query))
		pulse_disconnect(lib, &conn)
		for info in query.infos {
			out << info
		}
		if query.infos.len > 0 {
			return
		}
	}
	out << DeviceInfo{
		id:          ''
		name:        'Default PulseAudio device'
		is_default:  true
		device_type: device_type
	}
}

fn pulse_to_format(format int) Format {
	return match format {
		0 { .u8 } // PA_SAMPLE_U8
		3 { .s16 } // PA_SAMPLE_S16LE
		5 { .f32 } // PA_SAMPLE_FLOAT32LE
		7 { .s32 } // PA_SAMPLE_S32LE
		9 { .s24 } // PA_SAMPLE_S24LE
		else { .unknown }
	}
}

fn pulse_from_format(format Format) int {
	return match format {
		.unknown { 5 }
		.u8 { 0 }
		.s16 { 3 }
		.s24 { 9 }
		.s32 { 7 }
		.f32 { 5 }
	}
}

fn pulse_device_init(d &Device) string {
	lib :: &PulseLib(d.context.backend_data)
	pd := &PulseDevice{
		@allocator: d.context.allocator
	}
	d.backend_data = pd
	if d.device_type.is_playback() {
		msg :: pulse_open_stream(d, lib, &d.playback, d.config.playback, true)
		if msg != '' {
			pulse_device_uninit(d)
			return msg
		}
	}
	if d.device_type.is_capture() {
		msg :: pulse_open_stream(d, lib, &d.capture, d.config.capture, false)
		if msg != '' {
			pulse_device_uninit(d)
			return msg
		}
	}
	return ''
}

// pulse_open_stream opens the simple stream of one direction.
// pulse_open_stream returns an error message, or an empty string on success.
fn pulse_open_stream(d &Device, lib &PulseLib, s &DeviceStream, stream_cfg DeviceStreamConfig, is_playback bool) string {
	pd := &PulseDevice(d.backend_data)
	cfg :: d.config
	server :: lib.server_spec
	format := if stream_cfg.format != .unknown { stream_cfg.format } else { pulse_to_format(server.format) }
	if format == .unknown {
		format = .f32
	}
	channels := if stream_cfg.channels > 0 { stream_cfg.channels } else { int(server.channels) }
	if channels < 1 {
		channels = c_default_channels
	}
	rate := if cfg.sample_rate > 0 { cfg.sample_rate } else { int(server.rate) }
	if rate < 1 {
		rate = c_default_sample_rate
	}
	spec := PulseSampleSpec{
		format:   pulse_from_format(format)
		rate:     u32(rate)
		channels: u8(channels)
	}
	period := if cfg.period_pcm_frames > 0 {
		if cfg.sample_rate > 0 {
			cfg.period_pcm_frames * rate / cfg.sample_rate
		} else {
			cfg.period_pcm_frames
		}
	} else {
		rate * (if cfg.period_ms > 0 { cfg.period_ms } else { c_default_period_ms }) / 1000
	}
	if period < 16 {
		period = 16
	}
	periods :: if cfg.periods > 0 { cfg.periods } else { c_default_periods }
	period_bytes :: u32(period * pcm_frame_bytes(format, channels))
	attr := PulseBufferAttr{
		maxlength: 0xffffffff
		tlength:   period_bytes * u32(periods)
		prebuf:    0xffffffff
		minreq:    period_bytes
		fragsize:  period_bytes
	}
	app_name :: d.context.app_name.clone(context.temp_allocator)
	device_name :: stream_cfg.device_id.clone(context.temp_allocator)
	error_code := 0
	stream :: pulse_simple_new_call(lib.simple_new, nil, &void(app_name.str), if is_playback {
		c_pulse_stream_playback
	} else {
		c_pulse_stream_record
	}, if stream_cfg.device_id != '' { &void(device_name.str) } else { nil }, &void(if is_playback {
		'playback'.str
	} else {
		'capture'.str
	}), &spec, nil, &attr, &error_code)
	if stream == nil {
		msg :: cstring_to_wstring(&u8(pulse_pi(lib.strerror, error_code)), context.temp_allocator)
		return 'pa_simple_new: ${msg}'@(context.temp_allocator)
	}
	if is_playback {
		pd.playback = stream
	} else {
		pd.capture = stream
	}
	s.internal_format = format
	s.internal_channels = channels
	s.internal_sample_rate = rate
	s.internal_period_pcm_frames = period
	s.internal_periods = periods
	s.name = if stream_cfg.device_id != '' { stream_cfg.device_id } else { 'default' }
	return ''
}

fn pulse_device_uninit(d &Device) {
	lib :: &PulseLib(d.context.backend_data)
	pd := &PulseDevice(d.backend_data)
	for stream in [2]&void{pd.playback, pd.capture} {
		if stream != nil {
			pulse_vp(lib.simple_free, stream)
		}
	}
	d.context.allocator.free(pd)
	d.backend_data = nil
}

// pulse_device_start starts device `d`.
// NOTE: pulse_device_start will discard any frames left from a previous start
// The simple stream is NOT thread safe. Blocking reads/writes are guaranteed to return within some period
fn pulse_device_start(d &Device) string {
	lib :: &PulseLib(d.context.backend_data)
	pd := &PulseDevice(d.backend_data)
	if pd.is_started {
		for stream in [2]&void{pd.playback, pd.capture} {
			if stream != nil {
				pulse_ipp(lib.simple_flush, stream, nil)
			}
		}
	}
	pd.is_started = true
	return ''
}

fn pulse_write(d &Device, src &void, pcm_frames int) int {
	lib :: &PulseLib(d.context.backend_data)
	s :: &d.playback
	error_code := 0
	if pulse_ippup(lib.simple_write, (&PulseDevice(d.backend_data)).playback, src, usize(pcm_frames * pcm_frame_bytes(s.internal_format, s.internal_channels)), &error_code) < 0 {
		return -1
	}
	return pcm_frames
}

fn pulse_read(d &Device, dst &void, pcm_frames int) int {
	lib :: &PulseLib(d.context.backend_data)
	s :: &d.capture
	error_code := 0
	if pulse_ippup(lib.simple_read, (&PulseDevice(d.backend_data)).capture, dst, usize(pcm_frames * pcm_frame_bytes(s.internal_format, s.internal_channels)), &error_code) < 0 {
		return -1
	}
	return pcm_frames
}
