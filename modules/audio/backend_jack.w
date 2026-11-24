// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import dl

// The backend loads libjack at run time and calls the functions through these C casts of `dlsym` pointers.
// The letters after `w_jack_` are the return type and the parameter types. `i` is int, `p` pointer, `u` unsigned and `v` void.

jack_c :: $system_library 'libc'
$c jack_c {
	#define w_jack_client_open(f, name, options, status) (((void* (*)(const char*, int, int*, ...))(f))(name, options, status))
	#define w_jack_ip(f, a) (((int (*)(void*))(f))(a))
	#define w_jack_ipp(f, a, b) (((int (*)(void*, void*))(f))(a, b))
	#define w_jack_ippp(f, a, b, c) (((int (*)(void*, void*, void*))(f))(a, b, c))
	#define w_jack_up(f, a) (((unsigned int (*)(void*))(f))(a))
	#define w_jack_pppu(f, a, b) (((void* (*)(void*, unsigned int))(f))(a, b))
	#define w_jack_ppppu(f, a, b, c, d) (((void* (*)(void*, void*, void*, unsigned long))(f))(a, b, c, d))
	#define w_jack_port_register(f, a, b, c, d, e) (((void* (*)(void*, void*, void*, unsigned long, unsigned long))(f))(a, b, c, d, e))
	#define w_jack_pp(f, a) (((void* (*)(void*))(f))(a))
	#define w_jack_vp(f, a) (((void (*)(void*))(f))(a))
}

fn jack_client_open_call(f &void, name &void, options int, status &int) &void $foreign jack_c 'w_jack_client_open'

fn jack_ip(f &void, a &void) int $foreign jack_c 'w_jack_ip'

fn jack_ipp(f &void, a &void, b &void) int $foreign jack_c 'w_jack_ipp'

fn jack_ippp(f &void, a &void, b &void, c &void) int $foreign jack_c 'w_jack_ippp'

fn jack_up(f &void, a &void) u32 $foreign jack_c 'w_jack_up'

fn jack_pppu(f &void, a &void, b u32) &void $foreign jack_c 'w_jack_pppu'

fn jack_ppppu(f &void, a &void, b &void, c &void, d usize) &void $foreign jack_c 'w_jack_ppppu'

fn jack_port_register_call(f &void, client &void, name &void, port_type &void, flags usize, buffer_size usize) &void $foreign jack_c 'w_jack_port_register'

fn jack_pp(f &void, a &void) &void $foreign jack_c 'w_jack_pp'

fn jack_vp(f &void, a &void) $foreign jack_c 'w_jack_vp'

c_jack_no_start_server :: 1 // JackNoStartServer
c_jack_port_is_input :: 1 // JackPortIsInput
c_jack_port_is_output :: 2 // JackPortIsOutput
c_jack_port_is_physical :: 4 // JackPortIsPhysical
c_jack_audio_type :: '32 bit float mono audio' // JACK_DEFAULT_AUDIO_TYPE

struct JACKLib {
	handle               &void = nil
	missing              string // first symbol not found
	client_open          &void = nil
	client_close         &void = nil
	get_sample_rate      &void = nil
	get_buffer_size      &void = nil
	set_process_callback &void = nil
	port_register        &void = nil
	port_get_buffer      &void = nil
	port_name            &void = nil
	activate             &void = nil
	deactivate           &void = nil
	get_ports            &void = nil
	connect              &void = nil
	free                 &void = nil
}

struct JACKDevice {
	client             &void = nil
	playback_ports     [c_max_channels]&void
	capture_ports      [c_max_channels]&void
	playback_scratch   []f32 // interleaved frames of playback ports
	capture_scratch    []f32 // interleaved frames of capture ports
	scratch_pcm_frames int
}

fn jack_backend() BackendVTable {
	return BackendVTable{
		kind:            .jack
		name:            'jack'
		context_init_:   jack_context_init
		context_uninit_: jack_context_uninit
		enumerate_:      jack_enumerate
		device_init_:    jack_device_init
		device_uninit_:  jack_device_uninit
		device_start_:   jack_device_start
		device_stop_:    jack_device_stop
	}
}

fn jack_sym(lib &JACKLib, name string) &void {
	p :: dl.sym(lib.handle, name)
	if p == nil && lib.missing == '' {
		lib.missing = name
	}
	return p
}

fn jack_context_init(ctx &Context) string {
	handle := dl.open('libjack.so.0', dl.c_rtld_now)
	if handle == nil {
		handle = dl.open('libjack.so', dl.c_rtld_now)
	}
	if handle == nil {
		return 'libjack.so.0 not found'
	}
	lib := &JACKLib{
		handle:     handle
		@allocator: ctx.allocator
	}
	lib.client_open = jack_sym(lib, 'jack_client_open')
	lib.client_close = jack_sym(lib, 'jack_client_close')
	lib.get_sample_rate = jack_sym(lib, 'jack_get_sample_rate')
	lib.get_buffer_size = jack_sym(lib, 'jack_get_buffer_size')
	lib.set_process_callback = jack_sym(lib, 'jack_set_process_callback')
	lib.port_register = jack_sym(lib, 'jack_port_register')
	lib.port_get_buffer = jack_sym(lib, 'jack_port_get_buffer')
	lib.port_name = jack_sym(lib, 'jack_port_name')
	lib.activate = jack_sym(lib, 'jack_activate')
	lib.deactivate = jack_sym(lib, 'jack_deactivate')
	lib.get_ports = jack_sym(lib, 'jack_get_ports')
	lib.connect = jack_sym(lib, 'jack_connect')
	lib.free = jack_sym(lib, 'jack_free')
	msg := if lib.missing != '' { 'libjack has no `${lib.missing}`'@(context.temp_allocator) } else { '' }
	if msg == '' {
		// server must run or else no one gets jacked... ehehe
		client :: jack_open_client(lib, ctx.app_name)
		if client == nil {
			msg = 'no JACK server'
		} else {
			jack_ip(lib.client_close, client)
		}
	}
	if msg != '' {
		dl.close(handle)
		ctx.allocator.free(lib)
		return msg
	}
	ctx.backend_data = lib
	return ''
}

fn jack_context_uninit(ctx &Context) {
	lib := &JACKLib(ctx.backend_data)
	dl.close(lib.handle)
	ctx.allocator.free(lib)
}

// jack_open_client returns a new client of the running server, or `nil`.
fn jack_open_client(lib &JACKLib, app_name string) &void {
	name :: app_name.clone(context.temp_allocator)
	status := 0
	return jack_client_open_call(lib.client_open, &void(name.str), c_jack_no_start_server, &status)
}

// jack_physical_ports returns names of the physical ports with `flags`, or `nil` if there are none.
// See also: `jack_free` for freeing names.
fn jack_physical_ports(lib &JACKLib, client &void, flags int) &usize {
	return &usize(jack_ppppu(lib.get_ports, client, nil, &void(c_jack_audio_type.str), usize(flags | c_jack_port_is_physical)))
}

fn jack_count_ports(ports &usize) int {
	count := 0
	if ports != nil {
		for ports[count] != 0 {
			count++
		}
	}
	return count
}

fn jack_enumerate(ctx &Context, device_type DeviceType, out &[]DeviceInfo) {
	lib :: &JACKLib(ctx.backend_data)
	info := DeviceInfo{
		id:          ''
		name:        'JACK'
		is_default:  true
		device_type: device_type
		format:      .f32
	}
	client :: jack_open_client(lib, ctx.app_name)
	if client != nil {
		// playback goes to physical inputs of the server
		ports :: jack_physical_ports(lib, client, if device_type.is_playback() {
			c_jack_port_is_input
		} else {
			c_jack_port_is_output
		})
		info.channels_min = 1
		count :: jack_count_ports(ports)
		info.channels_max = if count > 0 { count } else { c_max_channels }
		if ports != nil {
			jack_vp(lib.free, ports)
		}
		rate :: int(jack_up(lib.get_sample_rate, client))
		info.sample_rate_min = rate
		info.sample_rate_max = rate
		jack_ip(lib.client_close, client)
	}
	out << info
}

fn jack_device_init(d &Device) string {
	lib :: &JACKLib(d.context.backend_data)
	alloc :: d.context.allocator
	client :: jack_open_client(lib, d.context.app_name)
	if client == nil {
		return 'jack_client_open failed'
	}
	jd := &JACKDevice{
		client:     client
		@allocator: alloc
	}
	d.backend_data = jd
	rate :: int(jack_up(lib.get_sample_rate, client))
	jd.scratch_pcm_frames = int(jack_up(lib.get_buffer_size, client))
	periods :: if d.config.periods > 0 { d.config.periods } else { c_default_periods }
	for is_playback in [2]bool{true, false} {
		if (is_playback && !d.device_type.is_playback()) || (!is_playback && !d.device_type.is_capture()) {
			continue
		}
		s := if is_playback { &d.playback } else { &d.capture }
		stream_cfg :: if is_playback { d.config.playback } else { d.config.capture }
		channels := stream_cfg.channels
		if channels < 1 {
			ports :: jack_physical_ports(lib, client, if is_playback {
				c_jack_port_is_input
			} else {
				c_jack_port_is_output
			})
			channels = jack_count_ports(ports)
			if ports != nil {
				jack_vp(lib.free, ports)
			}
		}
		if channels < 1 {
			channels = c_default_channels
		}
		if channels > c_max_channels {
			channels = c_max_channels
		}
		for ch in 0..channels {
			name :: if is_playback {
				'playback_${ch + 1}'@(context.temp_allocator)
			} else {
				'capture_${ch + 1}'@(context.temp_allocator)
			}
			port :: jack_port_register_call(lib.port_register, client, &void(name.str), &void(c_jack_audio_type.str), usize(if is_playback { c_jack_port_is_output } else { c_jack_port_is_input }), 0)
			if port == nil {
				jack_device_uninit(d)
				return 'jack_port_register failed'
			}
			if is_playback {
				jd.playback_ports[ch] = port
			} else {
				jd.capture_ports[ch] = port
			}
		}
		if is_playback {
			jd.playback_scratch = []f32{len: jd.scratch_pcm_frames * channels, @allocator: alloc}
		} else {
			jd.capture_scratch = []f32{len: jd.scratch_pcm_frames * channels, @allocator: alloc}
		}
		s.internal_format = .f32
		s.internal_channels = channels
		s.internal_sample_rate = rate
		s.internal_period_pcm_frames = jd.scratch_pcm_frames
		s.internal_periods = periods
		s.name = 'JACK'
	}
	if jack_ippp(lib.set_process_callback, client, &void(jack_process), d) != 0 {
		jack_device_uninit(d)
		return 'jack_set_process_callback failed'
	}
	return ''
}

fn jack_device_uninit(d &Device) {
	lib :: &JACKLib(d.context.backend_data)
	jd := &JACKDevice(d.backend_data)
	// closing the client unregisters its ports
	jack_ip(lib.client_close, jd.client)
	if jd.playback_scratch.cap > 0 {
		jd.playback_scratch.free()
	}
	if jd.capture_scratch.cap > 0 {
		jd.capture_scratch.free()
	}
	d.context.allocator.free(jd)
	d.backend_data = nil
}

// jack_process is the process callback of the client and returns `0` for JACK.
// This is the JACK audio thread.
fn jack_process(buffer_pcm_frames u32, arg &void) int {
	d := &Device(arg)
	jd := &JACKDevice(d.backend_data)
	lib :: &JACKLib(d.context.backend_data)
	total :: int(buffer_pcm_frames)
	is_playback :: d.device_type.is_playback()
	is_capture :: d.device_type.is_capture()
	playback_channels :: d.playback.internal_channels
	capture_channels :: d.capture.internal_channels
	// the scratch buffers have a period, a larger buffer size of the server is processed in parts
	done := 0
	for done < total {
		pcm_frames :: if total - done < jd.scratch_pcm_frames { total - done } else { jd.scratch_pcm_frames }
		if is_capture {
			for ch in 0..capture_channels {
				port_buffer :: &f32(jack_pppu(lib.port_get_buffer, jd.capture_ports[ch], buffer_pcm_frames))
				for i in 0..pcm_frames {
					jd.capture_scratch[i * capture_channels + ch] = port_buffer[done + i]
				}
			}
		}
		d.process(if is_playback { jd.playback_scratch.data } else { nil }, if is_capture {
			jd.capture_scratch.data
		} else {
			nil
		}, pcm_frames)
		if is_playback {
			for ch in 0..playback_channels {
				port_buffer := &f32(jack_pppu(lib.port_get_buffer, jd.playback_ports[ch], buffer_pcm_frames))
				for i in 0..pcm_frames {
					port_buffer[done + i] = jd.playback_scratch[i * playback_channels + ch]
				}
			}
		}
		done += pcm_frames
	}
	return 0
}

// jack_connect_ports connects the ports of `d` to the physical ports of the server.
fn jack_connect_ports(lib &JACKLib, jd &JACKDevice, d &Device, is_playback bool) {
	ports :: jack_physical_ports(lib, jd.client, if is_playback { c_jack_port_is_input } else { c_jack_port_is_output })
	if ports == nil {
		return
	}
	channels :: if is_playback { d.playback.internal_channels } else { d.capture.internal_channels }
	count :: jack_count_ports(ports)
	for ch in 0..channels {
		if ch >= count {
			break
		}
		own_name :: jack_pp(lib.port_name, if is_playback { jd.playback_ports[ch] } else { jd.capture_ports[ch] })
		physical_name :: &void(ports[ch])
		if is_playback {
			jack_ippp(lib.connect, jd.client, own_name, physical_name)
		} else {
			jack_ippp(lib.connect, jd.client, physical_name, own_name)
		}
	}
	jack_vp(lib.free, ports)
}

fn jack_device_start(d &Device) string {
	lib :: &JACKLib(d.context.backend_data)
	jd :: &JACKDevice(d.backend_data)
	if jack_ip(lib.activate, jd.client) != 0 {
		return 'jack_activate failed'
	}
	if d.device_type.is_playback() {
		jack_connect_ports(lib, jd, d, true)
	}
	if d.device_type.is_capture() {
		jack_connect_ports(lib, jd, d, false)
	}
	return ''
}

fn jack_device_stop(d &Device) string {
	lib :: &JACKLib(d.context.backend_data)
	if jack_ip(lib.deactivate, (&JACKDevice(d.backend_data)).client) != 0 {
		return 'jack_deactivate failed'
	}
	return ''
}
