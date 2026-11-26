// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import dl
$import mem
$import async.atomic

// The backend loads libasound at run time and calls its fns through `dlsym` pointers. The letters after `w_alsa_`
// are the return type and the parameter types. `i` is int, `l` long, `p` pointer and `u` unsigned long.
// The C backend calls the `dlsym` pointers via C casts. VM and `jit` call via libffi.
alsa_c :: $system_library 'libc'

$if @backend.c {
	$c alsa_c {
		#include <stdlib.h>
		#define w_alsa_i(f) (((int (*)(void))(f))())
		#define w_alsa_ip(f, a) (((int (*)(void*))(f))(a))
		#define w_alsa_ipp(f, a, b) (((int (*)(void*, void*))(f))(a, b))
		#define w_alsa_ippi(f, a, b, c) (((int (*)(void*, void*, int))(f))(a, b, c))
		#define w_alsa_ippp(f, a, b, c) (((int (*)(void*, void*, void*))(f))(a, b, c))
		#define w_alsa_ipppp(f, a, b, c, d) (((int (*)(void*, void*, void*, void*))(f))(a, b, c, d))
		#define w_alsa_ippu(f, a, b, c) (((int (*)(void*, void*, unsigned long))(f))(a, b, c))
		#define w_alsa_ipii(f, a, b, c) (((int (*)(void*, int, int))(f))(a, b, c))
		#define w_alsa_ippii(f, a, b, c, d) (((int (*)(void*, void*, int, int))(f))(a, b, c, d))
		#define w_alsa_iipp(f, a, b, c) (((int (*)(int, void*, void*))(f))(a, b, c))
		#define w_alsa_lppu(f, a, b, c) (((long (*)(void*, void*, unsigned long))(f))(a, b, c))
		#define w_alsa_pi(f, a) (((void* (*)(int))(f))(a))
		#define w_alsa_ppp(f, a, b) (((void* (*)(void*, void*))(f))(a, b))
	}

	fn alsa_i(f &void) int $foreign alsa_c 'w_alsa_i'

	fn alsa_ip(f &void, a &void) int $foreign alsa_c 'w_alsa_ip'

	fn alsa_ipp(f &void, a &void, b &void) int $foreign alsa_c 'w_alsa_ipp'

	fn alsa_ippi(f &void, a &void, b &void, c int) int $foreign alsa_c 'w_alsa_ippi'

	fn alsa_ippp(f &void, a &void, b &void, c &void) int $foreign alsa_c 'w_alsa_ippp'

	fn alsa_ipppp(f &void, a &void, b &void, c &void, d &void) int $foreign alsa_c 'w_alsa_ipppp'

	fn alsa_ippu(f &void, a &void, b &void, c usize) int $foreign alsa_c 'w_alsa_ippu'

	fn alsa_ipii(f &void, a &void, b int, c int) int $foreign alsa_c 'w_alsa_ipii'

	fn alsa_ippii(f &void, a &void, b &void, c int, d int) int $foreign alsa_c 'w_alsa_ippii'

	fn alsa_iipp(f &void, a int, b &void, c &void) int $foreign alsa_c 'w_alsa_iipp'

	fn alsa_lppu(f &void, a &void, b &void, c usize) isize $foreign alsa_c 'w_alsa_lppu'

	fn alsa_pi(f &void, a int) &void $foreign alsa_c 'w_alsa_pi'

	fn alsa_ppp(f &void, a &void, b &void) &void $foreign alsa_c 'w_alsa_ppp'
} $else {
	fn alsa_i(f &void) int {
		return c_int(c_call(f))
	}

	fn alsa_ip(f &void, a &void) int {
		return c_int(c_call(f, c_ptr(a)))
	}

	fn alsa_ipp(f &void, a &void, b &void) int {
		return c_int(c_call(f, c_ptr(a), c_ptr(b)))
	}

	fn alsa_ippi(f &void, a &void, b &void, c int) int {
		return c_int(c_call(f, c_ptr(a), c_ptr(b), c_arg(c)))
	}

	fn alsa_ippp(f &void, a &void, b &void, c &void) int {
		return c_int(c_call(f, c_ptr(a), c_ptr(b), c_ptr(c)))
	}

	fn alsa_ipppp(f &void, a &void, b &void, c &void, d &void) int {
		return c_int(c_call(f, c_ptr(a), c_ptr(b), c_ptr(c), c_ptr(d)))
	}

	fn alsa_ippu(f &void, a &void, b &void, c usize) int {
		return c_int(c_call(f, c_ptr(a), c_ptr(b), u64(c)))
	}

	fn alsa_ipii(f &void, a &void, b int, c int) int {
		return c_int(c_call(f, c_ptr(a), c_arg(b), c_arg(c)))
	}

	fn alsa_ippii(f &void, a &void, b &void, c int, d int) int {
		return c_int(c_call(f, c_ptr(a), c_ptr(b), c_arg(c), c_arg(d)))
	}

	fn alsa_iipp(f &void, a int, b &void, c &void) int {
		return c_int(c_call(f, c_arg(a), c_ptr(b), c_ptr(c)))
	}

	fn alsa_lppu(f &void, a &void, b &void, c usize) isize {
		return isize(i64(c_call(f, c_ptr(a), c_ptr(b), u64(c))))
	}

	fn alsa_pi(f &void, a int) &void {
		return &void(c_call(f, c_arg(a)))
	}

	fn alsa_ppp(f &void, a &void, b &void) &void {
		return &void(c_call(f, c_ptr(a), c_ptr(b)))
	}
}

fn alsa_c_free(p &void) $foreign alsa_c 'free'

c_alsa_stream_playback :: 0 // SND_PCM_STREAM_PLAYBACK
c_alsa_stream_capture :: 1 // SND_PCM_STREAM_CAPTURE
c_alsa_nonblock :: 1 // SND_PCM_NONBLOCK
c_alsa_access_rw_interleaved :: 3 // SND_PCM_ACCESS_RW_INTERLEAVED
c_alsa_default_rate :: 48000

struct ALSALib {
	handle                  &void = nil
	missing                 string // first symbol not found
	pcm_open                &void = nil
	pcm_close               &void = nil
	pcm_prepare             &void = nil
	pcm_drop                &void = nil
	pcm_recover             &void = nil
	pcm_writei              &void = nil
	pcm_readi               &void = nil
	hw_params_malloc        &void = nil
	hw_params_free          &void = nil
	hw_params_any           &void = nil
	hw_params_set_access    &void = nil
	hw_params_test_format   &void = nil
	hw_params_set_format    &void = nil
	hw_params_set_channels  &void = nil // `snd_pcm_hw_params_set_channels_near`
	hw_params_set_resample  &void = nil
	hw_params_set_rate      &void = nil // `snd_pcm_hw_params_set_rate_near`
	hw_params_set_period    &void = nil // `snd_pcm_hw_params_set_period_size_near`
	hw_params_set_buffer    &void = nil // `snd_pcm_hw_params_set_buffer_size_near`
	hw_params_apply         &void = nil // `snd_pcm_hw_params`
	hw_params_get_channels  &void = nil
	hw_params_get_rate      &void = nil
	hw_params_get_period    &void = nil
	hw_params_get_buffer    &void = nil
	sw_params_malloc        &void = nil
	sw_params_free          &void = nil
	sw_params_current       &void = nil
	sw_params_set_avail_min &void = nil
	sw_params_set_start     &void = nil // `snd_pcm_sw_params_set_start_threshold`
	sw_params_apply         &void = nil // `snd_pcm_sw_params`
	strerror                &void = nil
	name_hint               &void = nil
	name_get_hint           &void = nil
	name_free_hint          &void = nil
	error_set_handler       &void = nil
	config_free_global      &void = nil // `snd_config_update_free_global`, `nil` if libasound has none
}

// ALSADevice is the state of an ALSA device.
struct ALSADevice {
	playback_pcm &void = nil
	capture_pcm  &void = nil
}

// alsa_backend returns the vtable of the ALSA backend.
fn alsa_backend() BackendVTable {
	return BackendVTable{
		kind:            .alsa
		name:            'alsa'
		context_init_:   alsa_context_init
		context_uninit_: alsa_context_uninit
		enumerate_:      alsa_enumerate
		device_init_:    alsa_device_init
		device_uninit_:  alsa_device_uninit
		device_start_:   alsa_device_start
		device_stop_:    alsa_device_stop
		write_:          alsa_write
		read_:           alsa_read
	}
}

fn alsa_sym(lib &ALSALib, name string) &void {
	p :: dl.sym(lib.handle, name)
	if p == nil && lib.missing == '' {
		lib.missing = name
	}
	return p
}

fn alsa_context_init(ctx &Context) string {
	handle := dl.open('libasound.so.2', dl.c_rtld_now)
	if handle == nil {
		handle = dl.open('libasound.so', dl.c_rtld_now)
	}
	if handle == nil {
		return 'libasound.so.2 not found'
	}
	lib := &ALSALib{
		handle:     handle
		@allocator: ctx.allocator
	}
	lib.pcm_open = alsa_sym(lib, 'snd_pcm_open')
	lib.pcm_close = alsa_sym(lib, 'snd_pcm_close')
	lib.pcm_prepare = alsa_sym(lib, 'snd_pcm_prepare')
	lib.pcm_drop = alsa_sym(lib, 'snd_pcm_drop')
	lib.pcm_recover = alsa_sym(lib, 'snd_pcm_recover')
	lib.pcm_writei = alsa_sym(lib, 'snd_pcm_writei')
	lib.pcm_readi = alsa_sym(lib, 'snd_pcm_readi')
	lib.hw_params_malloc = alsa_sym(lib, 'snd_pcm_hw_params_malloc')
	lib.hw_params_free = alsa_sym(lib, 'snd_pcm_hw_params_free')
	lib.hw_params_any = alsa_sym(lib, 'snd_pcm_hw_params_any')
	lib.hw_params_set_access = alsa_sym(lib, 'snd_pcm_hw_params_set_access')
	lib.hw_params_test_format = alsa_sym(lib, 'snd_pcm_hw_params_test_format')
	lib.hw_params_set_format = alsa_sym(lib, 'snd_pcm_hw_params_set_format')
	lib.hw_params_set_channels = alsa_sym(lib, 'snd_pcm_hw_params_set_channels_near')
	lib.hw_params_set_resample = alsa_sym(lib, 'snd_pcm_hw_params_set_rate_resample')
	lib.hw_params_set_rate = alsa_sym(lib, 'snd_pcm_hw_params_set_rate_near')
	lib.hw_params_set_period = alsa_sym(lib, 'snd_pcm_hw_params_set_period_size_near')
	lib.hw_params_set_buffer = alsa_sym(lib, 'snd_pcm_hw_params_set_buffer_size_near')
	lib.hw_params_apply = alsa_sym(lib, 'snd_pcm_hw_params')
	lib.hw_params_get_channels = alsa_sym(lib, 'snd_pcm_hw_params_get_channels')
	lib.hw_params_get_rate = alsa_sym(lib, 'snd_pcm_hw_params_get_rate')
	lib.hw_params_get_period = alsa_sym(lib, 'snd_pcm_hw_params_get_period_size')
	lib.hw_params_get_buffer = alsa_sym(lib, 'snd_pcm_hw_params_get_buffer_size')
	lib.sw_params_malloc = alsa_sym(lib, 'snd_pcm_sw_params_malloc')
	lib.sw_params_free = alsa_sym(lib, 'snd_pcm_sw_params_free')
	lib.sw_params_current = alsa_sym(lib, 'snd_pcm_sw_params_current')
	lib.sw_params_set_avail_min = alsa_sym(lib, 'snd_pcm_sw_params_set_avail_min')
	lib.sw_params_set_start = alsa_sym(lib, 'snd_pcm_sw_params_set_start_threshold')
	lib.sw_params_apply = alsa_sym(lib, 'snd_pcm_sw_params')
	lib.strerror = alsa_sym(lib, 'snd_strerror')
	lib.name_hint = alsa_sym(lib, 'snd_device_name_hint')
	lib.name_get_hint = alsa_sym(lib, 'snd_device_name_get_hint')
	lib.name_free_hint = alsa_sym(lib, 'snd_device_name_free_hint')
	lib.error_set_handler = alsa_sym(lib, 'snd_lib_error_set_handler')
	lib.config_free_global = dl.sym(handle, 'snd_config_update_free_global')
	msg := if lib.missing != '' { 'libasound has no `${lib.missing}`'@(context.temp_allocator) } else { '' }
	if msg == '' && !alsa_has_default_device(lib) {
		// try next backend, like OSS or null, if ALSA has no device
		msg = 'no default ALSA device'
	}
	if msg != '' {
		alsa_close(lib, ctx.allocator)
		return msg
	}
	ctx.backend_data = lib
	return ''
}

// alsa_close frees the configuration libasound reads on the first `snd_pcm_open`, closes and frees `lib`.
fn alsa_close(lib &ALSALib, alloc mem.Allocator) {
	if lib.config_free_global != nil {
		alsa_i(lib.config_free_global)
	}
	dl.close(lib.handle)
	alloc.free(lib)
}

fn alsa_silent_error(file &char, line int, function &char, err int, fmt &char) {}

fn alsa_has_default_device(lib &ALSALib) bool {
	// libasound prints why `default` does not open
	alsa_ip(lib.error_set_handler, &void(alsa_silent_error))
	defer {
		alsa_ip(lib.error_set_handler, nil)
	}
	for stream in [2]int{c_alsa_stream_playback, c_alsa_stream_capture} {
		pcm := &void(nil)
		if alsa_ippii(lib.pcm_open, &void(&pcm), &void('default'.str), stream, c_alsa_nonblock) == 0 {
			alsa_ip(lib.pcm_close, pcm)
			return true
		}
	}
	return false
}

fn alsa_context_uninit(ctx &Context) {
	alsa_close(&ALSALib(ctx.backend_data), ctx.allocator)
}

fn alsa_error(lib &ALSALib, what string, code int) string {
	msg :: cstring_to_wstring(&u8(alsa_pi(lib.strerror, code)), context.temp_allocator)
	return '${what}: ${msg}'@(context.temp_allocator)
}

// alsa_hint returns value `id` of `hint`, or an empty string if `hint` has none. `alloc` allocates the result.
fn alsa_hint(lib &ALSALib, hint &void, id string, alloc mem.Allocator) string {
	p :: alsa_ppp(lib.name_get_hint, hint, &void(id.str))
	if p == nil {
		return ''
	}
	s :: cstring_to_wstring(&u8(p), alloc)
	alsa_c_free(p)
	return s
}

fn alsa_enumerate(ctx &Context, device_type DeviceType, out &[]DeviceInfo) {
	lib :: &ALSALib(ctx.backend_data)
	alloc :: out.allocator
	skip_ioid :: if device_type.is_playback() { 'Input' } else { 'Output' }
	has_default := false
	hint_list := &void(nil)
	if alsa_iipp(lib.name_hint, -1, &void('pcm'.str), &void(&hint_list)) == 0 && hint_list != nil {
		hints :: &usize(hint_list)
		i := 0
		for hints[i] != 0 {
			hint :: &void(hints[i])
			i++
			ioid :: alsa_hint(lib, hint, 'IOID', context.temp_allocator)
			if ioid == skip_ioid {
				continue
			}
			name :: alsa_hint(lib, hint, 'NAME', alloc)
			if name == '' {
				continue
			}
			desc :: alsa_hint(lib, hint, 'DESC', context.temp_allocator)
			is_default :: name == 'default'
			has_default = has_default || is_default
			out << DeviceInfo{
				id:          name
				name:        if desc == '' { name } else { desc.replace('\n', ' ', alloc) }
				is_default:  is_default
				device_type: device_type
			}
		}
		alsa_ip(lib.name_free_hint, hint_list)
	}
	if !has_default {
		out << DeviceInfo{
			id:          'default'
			name:        'Default ALSA device'
			is_default:  true
			device_type: device_type
		}
	}
}

fn alsa_format(format Format) int {
	return match format {
		.unknown { -1 }
		.u8 { 1 } // SND_PCM_FORMAT_U8
		.s16 { 2 } // SND_PCM_FORMAT_S16_LE
		.s24 { 32 } // SND_PCM_FORMAT_S24_3LE
		.s32 { 10 } // SND_PCM_FORMAT_S32_LE
		.f32 { 14 } // SND_PCM_FORMAT_FLOAT_LE
	}
}

fn alsa_period_pcm_frames(cfg DeviceConfig, rate int) int {
	if cfg.period_pcm_frames > 0 {
		return if cfg.sample_rate > 0 { cfg.period_pcm_frames * rate / cfg.sample_rate } else { cfg.period_pcm_frames }
	}
	ms :: if cfg.period_ms > 0 { cfg.period_ms } else { c_default_period_ms }
	return rate * ms / 1000
}

fn alsa_device_init(d &Device) string {
	lib :: &ALSALib(d.context.backend_data)
	ad := &ALSADevice{
		@allocator: d.context.allocator
	}
	d.backend_data = ad
	if d.device_type.is_playback() {
		msg :: alsa_open_stream(d, lib, &d.playback, d.config.playback, true)
		if msg != '' {
			alsa_device_uninit(d)
			return msg
		}
	}
	if d.device_type.is_capture() {
		msg :: alsa_open_stream(d, lib, &d.capture, d.config.capture, false)
		if msg != '' {
			alsa_device_uninit(d)
			return msg
		}
	}
	return ''
}

// alsa_open_stream opens and configures the PCM of one direction.
// alsa_open_stream returns an error message, or an empty string on success.
fn alsa_open_stream(d &Device, lib &ALSALib, s &DeviceStream, stream_cfg DeviceStreamConfig, is_playback bool) string {
	ad := &ALSADevice(d.backend_data)
	cfg :: d.config
	device_name :: if stream_cfg.device_id != '' {
		stream_cfg.device_id.clone(context.temp_allocator)
	} else {
		'default'
	}
	pcm := &void(nil)
	err := alsa_ippii(lib.pcm_open, &void(&pcm), &void(device_name.str), if is_playback {
		c_alsa_stream_playback
	} else {
		c_alsa_stream_capture
	}, 0)
	if err < 0 {
		return alsa_error(lib, 'snd_pcm_open `${device_name}`'@(context.temp_allocator), err)
	}
	if is_playback {
		ad.playback_pcm = pcm
	} else {
		ad.capture_pcm = pcm
	}
	hw := &void(nil)
	if alsa_ip(lib.hw_params_malloc, &void(&hw)) < 0 {
		return 'snd_pcm_hw_params_malloc failed'
	}
	defer {
		alsa_ip(lib.hw_params_free, hw)
	}
	err = alsa_ipp(lib.hw_params_any, pcm, hw)
	if err < 0 {
		return alsa_error(lib, 'snd_pcm_hw_params_any', err)
	}
	err = alsa_ippi(lib.hw_params_set_access, pcm, hw, c_alsa_access_rw_interleaved)
	if err < 0 {
		return alsa_error(lib, 'interleaved access', err)
	}
	// select requested format, else "best" one...
	format := Format.unknown
	if stream_cfg.format != .unknown
		&& alsa_ippi(lib.hw_params_test_format, pcm, hw, alsa_format(stream_cfg.format)) == 0 {
		format = stream_cfg.format
	} else {
		for candidate in [5]Format{.f32, .s32, .s16, .s24, .u8} {
			if alsa_ippi(lib.hw_params_test_format, pcm, hw, alsa_format(candidate)) == 0 {
				format = candidate
				break
			}
		}
	}
	if format == .unknown {
		return 'the device has no supported sample format'
	}
	err = alsa_ippi(lib.hw_params_set_format, pcm, hw, alsa_format(format))
	if err < 0 {
		return alsa_error(lib, 'snd_pcm_hw_params_set_format', err)
	}
	channels := u32(if stream_cfg.channels > 0 { stream_cfg.channels } else { c_default_channels })
	err = alsa_ippp(lib.hw_params_set_channels, pcm, hw, &void(&channels))
	if err < 0 {
		return alsa_error(lib, 'snd_pcm_hw_params_set_channels_near', err)
	}
	// the data converter resamples instead of ALSA
	alsa_ippi(lib.hw_params_set_resample, pcm, hw, 0)
	rate := u32(if cfg.sample_rate > 0 { cfg.sample_rate } else { c_alsa_default_rate })
	err = alsa_ipppp(lib.hw_params_set_rate, pcm, hw, &void(&rate), nil)
	if err < 0 {
		return alsa_error(lib, 'snd_pcm_hw_params_set_rate_near', err)
	}
	periods :: if cfg.periods > 0 { cfg.periods } else { c_default_periods }
	period := usize(alsa_period_pcm_frames(cfg, int(rate)))
	if period < 16 {
		period = 16
	}
	err = alsa_ipppp(lib.hw_params_set_period, pcm, hw, &void(&period), nil)
	if err < 0 {
		return alsa_error(lib, 'snd_pcm_hw_params_set_period_size_near', err)
	}
	buffer := period * usize(periods)
	err = alsa_ippp(lib.hw_params_set_buffer, pcm, hw, &void(&buffer))
	if err < 0 {
		return alsa_error(lib, 'snd_pcm_hw_params_set_buffer_size_near', err)
	}
	err = alsa_ipp(lib.hw_params_apply, pcm, hw)
	if err < 0 {
		return alsa_error(lib, 'snd_pcm_hw_params', err)
	}
	alsa_ipp(lib.hw_params_get_channels, hw, &void(&channels))
	alsa_ippp(lib.hw_params_get_rate, hw, &void(&rate), nil)
	alsa_ippp(lib.hw_params_get_period, hw, &void(&period), nil)
	alsa_ipp(lib.hw_params_get_buffer, hw, &void(&buffer))
	sw := &void(nil)
	if alsa_ip(lib.sw_params_malloc, &void(&sw)) < 0 {
		return 'snd_pcm_sw_params_malloc failed'
	}
	defer {
		alsa_ip(lib.sw_params_free, sw)
	}
	alsa_ipp(lib.sw_params_current, pcm, sw)
	alsa_ippu(lib.sw_params_set_avail_min, pcm, sw, period)
	// playback starts once the buffer is full, capture with the first read
	alsa_ippu(lib.sw_params_set_start, pcm, sw, if is_playback { buffer } else { usize(1) })
	err = alsa_ipp(lib.sw_params_apply, pcm, sw)
	if err < 0 {
		return alsa_error(lib, 'snd_pcm_sw_params', err)
	}
	s.internal_format = format
	s.internal_channels = int(channels)
	s.internal_sample_rate = int(rate)
	s.internal_period_pcm_frames = int(period)
	s.internal_periods = if period > 0 && buffer >= period { int(buffer / period) } else { periods }
	s.name = if stream_cfg.device_id != '' { stream_cfg.device_id } else { 'default' }
	return ''
}

fn alsa_device_uninit(d &Device) {
	lib :: &ALSALib(d.context.backend_data)
	ad := &ALSADevice(d.backend_data)
	if ad.playback_pcm != nil {
		alsa_ip(lib.pcm_close, ad.playback_pcm)
	}
	if ad.capture_pcm != nil {
		alsa_ip(lib.pcm_close, ad.capture_pcm)
	}
	d.context.allocator.free(ad)
	d.backend_data = nil
}

fn alsa_device_start(d &Device) string {
	lib :: &ALSALib(d.context.backend_data)
	ad :: &ALSADevice(d.backend_data)
	for pcm in [2]&void{ad.playback_pcm, ad.capture_pcm} {
		if pcm != nil {
			err :: alsa_ip(lib.pcm_prepare, pcm)
			if err < 0 {
				return alsa_error(lib, 'snd_pcm_prepare', err)
			}
		}
	}
	return ''
}

// alsa_device_stop discards buffered frames. A blocked `snd_pcm_writei` or `snd_pcm_readi` call then returns.
fn alsa_device_stop(d &Device) string {
	lib :: &ALSALib(d.context.backend_data)
	ad :: &ALSADevice(d.backend_data)
	for pcm in [2]&void{ad.playback_pcm, ad.capture_pcm} {
		if pcm != nil {
			alsa_ip(lib.pcm_drop, pcm)
		}
	}
	return ''
}

// alsa_transfer writes or reads `pcm_frames` frames and recovers from underruns and overruns.
// alsa_transfer returns frames written or read, or `-1` on error or if the device stops.
fn alsa_transfer(d &Device, pcm &void, buffer &void, pcm_frames int, pcm_frame_size int, is_playback bool) int {
	lib :: &ALSALib(d.context.backend_data)
	done := 0
	for done < pcm_frames {
		ptr :: &u8(buffer) + isize(done * pcm_frame_size)
		n :: alsa_lppu(if is_playback { lib.pcm_writei } else { lib.pcm_readi }, pcm, ptr, usize(pcm_frames - done))
		if n < 0 {
			if atomic.load_u32(&d.running) == u32(0) {
				return -1
			}
			// -EPIPE (xrun) and -ESTRPIPE (suspend) re-prepare the PCM
			if alsa_ipii(lib.pcm_recover, pcm, int(n), 1) < 0 {
				return -1
			}
			continue
		}
		done += int(n)
	}
	return pcm_frames
}

fn alsa_write(d &Device, src &void, pcm_frames int) int {
	s :: &d.playback
	return alsa_transfer(d, (&ALSADevice(d.backend_data)).playback_pcm, src, pcm_frames, pcm_frame_bytes(s.internal_format, s.internal_channels), true)
}

fn alsa_read(d &Device, dst &void, pcm_frames int) int {
	s :: &d.capture
	return alsa_transfer(d, (&ALSADevice(d.backend_data)).capture_pcm, dst, pcm_frames, pcm_frame_bytes(s.internal_format, s.internal_channels), false)
}
