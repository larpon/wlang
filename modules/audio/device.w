// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import time
$import async.atomic

pub enum BackendKind {
	null // no device
	custom // `BackendVTable` of `ContextConfig.custom`
	wasapi // Windows
	dsound // Windows DirectSound
	winmm // Windows multimedia waveOut/waveIn
	coreaudio // macOS and iOS
	sndio // OpenBSD and FreeBSD
	audio4 // NetBSD and OpenBSD audio(4)
	oss // FreeBSD and Linux Open Sound System
	pulseaudio
	alsa
	jack
	aaudio // Android 8+
	opensl // Android OpenSL ES
	webaudio // WASI module in browsers (uses JavaScript glue in `modules/audio/web/`)
	emscripten // Web Audio in browsers via Emscripten
}

pub enum DeviceType {
	playback
	capture
	duplex // capture and playback in one callback
	loopback // capture of a playback device (WASAPI only)
}

// is_playback returns `true` if `dt` is a playback device type.
pub fn (dt DeviceType) is_playback() bool {
	return dt == .playback || dt == .duplex
}

// is_capture returns `true` if `dt` is a capture device type.
pub fn (dt DeviceType) is_capture() bool {
	return dt == .capture || dt == .duplex || dt == .loopback
}

// ShareMode is for selecting if a device is shared with other programs.
pub enum ShareMode {
	shared
	exclusive
}

pub enum DeviceState {
	uninitialized
	stopped
	started
	starting
	stopping
}

pub enum DeviceNotification {
	started
	stopped
	rerouted
	interruption_began
	interruption_ended
	unlocked
	error // backend failed and the device stopped
}

pub enum PerformanceProfile {
	low_latency
	conservative
}

// DataCallback renders `pcm_frames` frames of the client format into `output` and gets `pcm_frames` captured frames in `input`.
// `output` is `nil` for capture devices and `input` is `nil` for playback devices.
// NOTE: callback runs on *audio thread* and should never block
pub alias DataCallback = fn (device &Device, output &void, input &void, pcm_frames int)

pub alias NotificationCallback = fn (device &Device, notification DeviceNotification)

pub struct DeviceInfo {
	id              string // backend specific value for `DeviceStreamConfig.device_id`
	name            string
	is_default      bool
	device_type     DeviceType
	format          Format = .unknown // native format or `.unknown` if any
	channels_min    int
	channels_max    int
	sample_rate_min int
	sample_rate_max int
}

// DeviceStreamConfig configures a stream in/out direction of a device.
// With zero or `.unknown`, values will result in letting the native select defaults.
@[params]
pub struct DeviceStreamConfig {
	format      Format = .f32
	channels    int
	channel_map ChannelMap
	device_id   string // empty means default device
	share_mode  ShareMode = .shared
}

@[params]
pub struct DeviceConfig {
	device_type            DeviceType = .playback
	sample_rate            int // `0` means native rate
	period_pcm_frames      int // frames of data callbacks or `0`
	period_ms              int = c_default_period_ms
	periods                int = c_default_periods
	performance_profile    PerformanceProfile = .low_latency
	playback               DeviceStreamConfig
	capture                DeviceStreamConfig
	data_callback          DataCallback = nil
	notification_callback  NotificationCallback = nil
	user_data              &void
	no_pre_silenced_output bool // `true` will disable clearing of buffer before data callback
	no_clip                bool // `true` to disable clipping `f32` output to -1.0..1.0
	resample_algorithm     ResampleAlgorithm = .linear
	mix_mode               ChannelMixMode = .rectangular
	manual_processing      bool // `true` to disable audio threading and enable `Device.process` to process frames
}

// DeviceStream is the client and the internal format of one direction of a device.
pub struct DeviceStream {
	format                     Format
	channels                   int
	channel_map                ChannelMap
	internal_format            Format
	internal_channels          int
	internal_sample_rate       int
	internal_channel_map       ChannelMap
	internal_period_pcm_frames int
	internal_periods           int
	name                       string
	converter                  &DataConverter
	client_buffer              []u8 // one period of client frames for the data callback
	f32_buffer                 []f32 // one period of client frames as `f32`
	internal_buffer            []u8 // one internal period for read and write backends
	cache_pcm_frames           int // `f32_buffer` frames not yet converted or delivered
	cache_pos                  int
}

// BackendVTable contains the common functions of the audio backend API.
// Functions that return a `string` return an error message, or an empty string on success.
// Each backend should implement `write_`/`read_` for calls from the device thread, or call `Device.process` from its own audio thread.
pub struct BackendVTable {
	kind            BackendKind
	name            string
	context_init_   fn (ctx &Context) string = nil
	context_uninit_ fn (ctx &Context) = nil
	enumerate_      fn (ctx &Context, device_type DeviceType, out &[]DeviceInfo) = nil
	device_init_    fn (d &Device) string = nil
	device_uninit_  fn (d &Device) = nil
	device_start_   fn (d &Device) string = nil
	device_stop_    fn (d &Device) string = nil
	write_          fn (d &Device, src &void, pcm_frames int) int = nil // frames written or `-1` on error
	read_           fn (d &Device, dst &void, pcm_frames int) int = nil // frames read or `-1` on error
	poll_           fn (d &Device) = nil // called for events after each period of a read and write backend
}

@[params]
pub struct ContextConfig {
	backends  []BackendKind // backends to try, in order, or empty to try *all* backends of the OS
	custom    BackendVTable
	app_name  string = 'W audio'
	allocator mem.Allocator
}

// Context is an initialized audio backend to enumerate and open devices.
pub struct Context {
	backend      BackendKind
	vtable       BackendVTable
	app_name     string
	allocator    mem.Allocator
	backend_data &void // state of the backend (not the union)
}

// new_context returns a heap allocated context of the first backend of `cfg` that initializes.
pub fn new_context(cfg ContextConfig) !&Context {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	candidates := if cfg.backends.len > 0 { cfg.backends } else { default_backends(alloc) }
	defer {
		if cfg.backends.len == 0 {
			candidates.free()
		}
	}
	if candidates.len == 0 {
		return error(c_no_backend_msg)
	}
	errors := []string{@allocator: context.temp_allocator}
	for kind in candidates {
		vtable :: if kind == .custom { cfg.custom } else { backend_vtable(kind) }
		if vtable.name == '' || vtable.device_init_ == nil {
			continue
		}
		ctx := &Context{
			backend:      kind
			vtable:       vtable
			app_name:     cfg.app_name
			allocator:    alloc
			backend_data: nil
			@allocator:   alloc
		}
		msg :: if vtable.context_init_ != nil { vtable.context_init_(ctx) } else { '' }
		if msg == '' {
			return ctx
		}
		errors << '${vtable.name}: ${msg}'@(context.temp_allocator)
		alloc.free(ctx)
	}
	if errors.len == 1 {
		return error('audio: ${errors[0]}'@error)
	}
	return error('audio: no backend could be initialized (${errors.join(', ', context.temp_allocator)})'@error)
}

// free frees `ctx` after it uninitializes the backend.
pub fn (ctx &Context) free() {
	if ctx.vtable.context_uninit_ != nil {
		ctx.vtable.context_uninit_(ctx)
	}
	ctx.allocator.free(ctx)
}

// backend_name returns the name of the backend.
pub fn (ctx &Context) backend_name() string {
	return ctx.vtable.name
}

// devices returns the devices of `device_type` allocated with `a`.
pub fn (ctx &Context) devices(device_type DeviceType, a mem.Allocator) []DeviceInfo {
	alloc :: __pick_allocator(a, context.@allocator)
	out := []DeviceInfo{@allocator: alloc}
	if ctx.vtable.enumerate_ != nil {
		ctx.vtable.enumerate_(ctx, device_type, &out)
	} else {
		out << DeviceInfo{
			id:          ''
			name:        'Default ${ctx.vtable.name} device'@(alloc)
			is_default:  true
			device_type: device_type
		}
	}
	return out
}

// Device represents an, open, playback, capture, duplex or loopback device
pub struct Device {
	context           &Context
	owns_context      bool
	config            DeviceConfig
	device_type       DeviceType
	sample_rate       int // client sample rate
	period_pcm_frames int // frames of each data callback
	playback          DeviceStream
	capture           DeviceStream
	duplex_ring       &RingBuffer
	backend_data      &void // state of the backend
	user_data         &void
	master_volume     f32 = f32(1.0)
	state_value       u32
	running           u32 // device thread loops while == `1`
	worker            thread
	has_worker        bool
	rng               LCG
	pcm_frames_played i64 // client frames rendered by data callback
}

// new_device returns a heap allocated device using `cfg`.
// The `Device` returned is a device opened by the backend that first succeeds in opening.
pub fn new_device(cfg DeviceConfig) !&Device {
	backends := default_backends(context.@allocator)
	defer {
		backends.free()
	}
	if backends.len == 0 {
		return error(c_no_backend_msg)
	}
	errors := []string{@allocator: context.temp_allocator}
	single_backend := []BackendKind{len: 1, @allocator: context.temp_allocator}
	for kind in backends {
		single_backend[0] = kind
		ctx := new_context(backends: single_backend) or {
			errors << err.msg().all_after('audio: ', context.temp_allocator)
			continue
		}
		d := ctx.new_device(cfg) or {
			errors << err.msg().all_after('audio: ', context.temp_allocator)
			ctx.free()
			continue
		}
		d.owns_context = true
		return d
	}
	return error('audio: no backend could open the device (${errors.join(', ', context.temp_allocator)})'@error)
}

// new_device returns a heap allocated device of `cfg` on `ctx`.
pub fn (ctx &Context) new_device(cfg DeviceConfig) !&Device {
	if cfg.data_callback == nil {
		return error('audio: device needs a `data_callback`')
	}
	alloc :: ctx.allocator
	d := &Device{
		context:      ctx
		config:       cfg
		device_type:  cfg.device_type
		playback:     DeviceStream{
			format:      cfg.playback.format
			channels:    cfg.playback.channels
			channel_map: cfg.playback.channel_map
			converter:   nil
		}
		capture:      DeviceStream{
			format:      cfg.capture.format
			channels:    cfg.capture.channels
			channel_map: cfg.capture.channel_map
			converter:   nil
		}
		duplex_ring:  nil
		backend_data: nil
		user_data:    cfg.user_data
		@allocator:   alloc
	}
	msg :: ctx.vtable.device_init_(d)
	if msg != '' {
		alloc.free(d)
		return error('audio: ${ctx.vtable.name} device: ${msg}'@error)
	}
	d.setup_streams() or {
		ctx.vtable.device_uninit_(d)
		alloc.free(d)
		return err
	}
	atomic.store_u32(&d.state_value, u32(DeviceState.stopped))
	return d
}

// setup_streams sets up client formats, converters and buffers after backend sets internal formats.
fn (d &Device) setup_streams() ! {
	alloc :: d.context.allocator
	cfg :: d.config
	native_rate :: if d.device_type.is_playback() {
		d.playback.internal_sample_rate
	} else {
		d.capture.internal_sample_rate
	}
	d.sample_rate = if cfg.sample_rate > 0 { cfg.sample_rate } else { native_rate }
	d.period_pcm_frames = if cfg.period_pcm_frames > 0 {
		cfg.period_pcm_frames
	} else {
		d.sample_rate * (if cfg.period_ms > 0 { cfg.period_ms } else { c_default_period_ms }) / 1000
	}
	if d.period_pcm_frames < 1 {
		d.period_pcm_frames = 1
	}
	if d.device_type.is_playback() {
		d.setup_stream(&d.playback, true, alloc)!
	}
	if d.device_type.is_capture() {
		d.setup_stream(&d.capture, false, alloc)!
	}
	if d.device_type == .duplex {
		d.duplex_ring = new_ring_buffer(d.period_pcm_frames * 8, d.capture.channels, alloc)!
	}
}

fn (d &Device) setup_stream(s &DeviceStream, is_playback bool, alloc mem.Allocator) ! {
	if s.internal_channels < 1 || s.internal_sample_rate < 1 || s.internal_format == .unknown {
		return error('audio: the backend reported no internal format')
	}
	if s.format == .unknown {
		s.format = s.internal_format
	}
	if s.channels == 0 {
		s.channels = s.internal_channels
	}
	if s.channel_map.channels != s.channels {
		s.channel_map = default_channel_map(s.channels)
	}
	if s.internal_channel_map.channels != s.internal_channels {
		s.internal_channel_map = default_channel_map(s.internal_channels)
	}
	if s.internal_period_pcm_frames < 1 {
		s.internal_period_pcm_frames = s.internal_sample_rate * c_default_period_ms / 1000
	}
	if is_playback {
		s.converter = new_data_converter(
			format_in:       .f32
			format_out:      s.internal_format
			channels_in:     s.channels
			channels_out:    s.internal_channels
			sample_rate_in:  d.sample_rate
			sample_rate_out: s.internal_sample_rate
			channel_map_in:  s.channel_map
			channel_map_out: s.internal_channel_map
			mix_mode:        d.config.mix_mode
			algorithm:       d.config.resample_algorithm
			dither:          .triangle
			allocator:       alloc
		)!
	} else {
		s.converter = new_data_converter(
			format_in:       s.internal_format
			format_out:      .f32
			channels_in:     s.internal_channels
			channels_out:    s.channels
			sample_rate_in:  s.internal_sample_rate
			sample_rate_out: d.sample_rate
			channel_map_in:  s.internal_channel_map
			channel_map_out: s.channel_map
			mix_mode:        d.config.mix_mode
			algorithm:       d.config.resample_algorithm
			allocator:       alloc
		)!
	}
	s.client_buffer = []u8{len: d.period_pcm_frames * pcm_frame_bytes(s.format, s.channels), @allocator: alloc}
	s.f32_buffer = []f32{len: d.period_pcm_frames * s.channels, @allocator: alloc}
	internal_bytes :: s.internal_period_pcm_frames * pcm_frame_bytes(s.internal_format, s.internal_channels)
	s.internal_buffer = []u8{len: internal_bytes, @allocator: alloc}
	s.cache_pos = 0
	s.cache_pcm_frames = if is_playback { 0 } else { 0 }
}

// free frees `d`.
// free also frees `context` if `new_device` created the context.
// free also stops and closes `d` before freeing.
pub fn (d &Device) free() {
	d.stop() or {}
	d.context.vtable.device_uninit_(d)
	alloc :: d.context.allocator
	for s in [2]&DeviceStream{&d.playback, &d.capture} {
		if s.converter != nil {
			s.converter.free()
			s.client_buffer.free()
			s.f32_buffer.free()
			s.internal_buffer.free()
		}
	}
	if d.duplex_ring != nil {
		d.duplex_ring.free()
	}
	ctx := d.context
	owns :: d.owns_context
	alloc.free(d)
	if owns {
		ctx.free()
	}
}

// get_state returns the `DeviceState` of `d`.
pub fn (d &Device) get_state() DeviceState {
	return DeviceState(int(atomic.load_u32(&d.state_value)))
}

// is_started returns `true` if `d` is started.
pub fn (d &Device) is_started() bool {
	return d.get_state() == .started
}

// backend returns the backend of `d`.
pub fn (d &Device) backend() BackendKind {
	return d.context.backend
}

// playback_format returns the *client* format of the playback.
pub fn (d &Device) playback_format() DataFormat {
	return DataFormat{
		format:      d.playback.format
		channels:    d.playback.channels
		sample_rate: d.sample_rate
	}
}

// capture_format returns the *client* format of the capture.
pub fn (d &Device) capture_format() DataFormat {
	return DataFormat{
		format:      d.capture.format
		channels:    d.capture.channels
		sample_rate: d.sample_rate
	}
}

// latency_pcm_frames returns the buffering of the backend in *client* frames. Useful for latency compensation.
pub fn (d &Device) latency_pcm_frames() int {
	s :: if d.device_type.is_playback() { &d.playback } else { &d.capture }
	if s.internal_sample_rate < 1 {
		return 0
	}
	return int(i64(s.internal_period_pcm_frames) * i64(s.internal_periods) * i64(d.sample_rate) / i64(s.internal_sample_rate))
}

// set_master_volume sets volume applied to the playback output.
pub fn (d &Device) set_master_volume(volume f32) {
	d.master_volume = volume
}

// get_master_volume returns volume applied to the playback output.
pub fn (d &Device) get_master_volume() f32 {
	return d.master_volume
}

// set_master_volume_db sets volume applied to playback output to `db` decibels.
pub fn (d &Device) set_master_volume_db(db f32) {
	d.master_volume = db_to_linear(db)
}

fn (d &Device) notify(notification DeviceNotification) {
	if d.config.notification_callback != nil {
		d.config.notification_callback(d, notification)
	}
}

// start starts `d`.
pub fn (d &Device) start() ! {
	state :: d.get_state()
	if state == .started {
		return
	}
	if state != .stopped {
		return error('audio: device can not start in state ${state}'@error)
	}
	atomic.store_u32(&d.state_value, u32(DeviceState.starting))
	d.playback.cache_pcm_frames = 0
	d.playback.cache_pos = 0
	d.capture.cache_pcm_frames = 0
	if d.duplex_ring != nil {
		d.duplex_ring.reset()
	}
	if d.context.vtable.device_start_ != nil {
		msg :: d.context.vtable.device_start_(d)
		if msg != '' {
			atomic.store_u32(&d.state_value, u32(DeviceState.stopped))
			return error('audio: start failed: ${msg}'@error)
		}
	}
	atomic.store_u32(&d.state_value, u32(DeviceState.started))
	if !d.config.manual_processing && (d.context.vtable.write_ != nil || d.context.vtable.read_ != nil) {
		atomic.store_u32(&d.running, u32(1))
		$if @backend.c {
			d.worker = spawn d.run_worker()
			d.has_worker = true
		}
	}
	d.notify(.started)
}

// stop stops `d` and waits until the data callback returns.
pub fn (d &Device) stop() ! {
	state :: d.get_state()
	if state != .started {
		return
	}
	atomic.store_u32(&d.state_value, u32(DeviceState.stopping))
	atomic.store_u32(&d.running, u32(0))
	msg :: if d.context.vtable.device_stop_ != nil { d.context.vtable.device_stop_(d) } else { '' }
	if d.has_worker {
		d.worker.wait()
		d.has_worker = false
	}
	atomic.store_u32(&d.state_value, u32(DeviceState.stopped))
	d.notify(.stopped)
	if msg != '' {
		return error('audio: stop failed: ${msg}'@error)
	}
}

fn (d &Device) run_worker() {
	for atomic.load_u32(&d.running) == u32(1) {
		if d.run_period() < 0 {
			return
		}
	}
}

// run_period runs the read, process and write steps of one period of a read and write backend.
// run_period returns the frames processed, or `-1` if the backend fails.
fn (d &Device) run_period() int {
	vt :: d.context.vtable
	pb := &d.playback
	cap := &d.capture
	done := 0
	if d.device_type.is_capture() {
		got :: vt.read_(d, cap.internal_buffer.data, cap.internal_period_pcm_frames)
		if got < 0 {
			d.fail()
			return -1
		}
		d.process(nil, cap.internal_buffer.data, got)
		done = got
	}
	if d.device_type.is_playback() {
		pcm_frames :: pb.internal_period_pcm_frames
		d.process(pb.internal_buffer.data, nil, pcm_frames)
		if vt.write_(d, pb.internal_buffer.data, pcm_frames) < 0 {
			d.fail()
			return -1
		}
		done = pcm_frames
	}
	if vt.poll_ != nil {
		vt.poll_(d)
	}
	return done
}

// pump pumps a *started* device for `duration` so it plays and captures.
// pump returns `false` if the device stopped.
// On C backend a device thread plays at the same time. VM, `jit` and WASI have no threading so calling thread
// renders periods at backend's tick rate.
// pump should be called by programs in the main loop/thread instead of sleeping or doing other waiting methods.
pub fn (d &Device) pump(duration time.Duration) bool {
	vt :: d.context.vtable
	if d.has_worker || d.config.manual_processing || (vt.write_ == nil && vt.read_ == nil) {
		if atomic.load_u32(&d.running) == u32(1) || d.has_worker || d.get_state() == .started {
			time.sleep(duration)
		}
		return d.get_state() == .started && (!d.has_worker || atomic.load_u32(&d.running) == u32(1))
	}
	if atomic.load_u32(&d.running) != u32(1) {
		return false
	}
	rate :: if d.device_type.is_playback() { d.playback.internal_sample_rate } else { d.capture.internal_sample_rate }
	pcm_frames_max :: i64(duration) * i64(rate) / i64(time.second)
	done := i64(0)
	for done < pcm_frames_max && atomic.load_u32(&d.running) == u32(1) {
		n :: d.run_period()
		if n <= 0 {
			break
		}
		done += i64(n)
	}
	return atomic.load_u32(&d.running) == u32(1)
}

fn (d &Device) fail() {
	if atomic.load_u32(&d.running) == u32(1) {
		d.notify(.error)
	}
	atomic.store_u32(&d.running, u32(0))
}

// process processes `pcm_frames` captured frames at `input` and `pcm_frames` frames to play into `output` (internal format).
// Data callbacks receives whole periods of client frames.
// Both `output` and `input` pointers may be `nil`.
// Backends with custom audio threads, custom backends or `manual_processing` mode devices should call `process`.
pub fn (d &Device) process(output &void, input &void, pcm_frames int) {
	if input != nil && d.device_type.is_capture() {
		d.process_capture(input, pcm_frames)
	}
	if output != nil && d.device_type.is_playback() {
		d.process_playback(output, pcm_frames)
	}
}

fn (d &Device) process_capture(input &void, pcm_frames int) {
	s := &d.capture
	in_bytes :: pcm_frame_bytes(s.internal_format, s.internal_channels)
	consumed := 0
	for consumed < pcm_frames {
		room :: d.period_pcm_frames - s.cache_pcm_frames
		from :: &u8(input) + isize(consumed * in_bytes)
		res :: s.converter.process(from, pcm_frames - consumed, &s.f32_buffer[s.cache_pcm_frames * s.channels], room)
		consumed += res.pcm_frames_in
		s.cache_pcm_frames += res.pcm_frames_out
		if s.cache_pcm_frames == d.period_pcm_frames {
			if d.device_type == .duplex {
				d.duplex_ring.write(s.f32_buffer.data, s.cache_pcm_frames)
			} else {
				f32_to_pcm(s.client_buffer.data, s.format, s.f32_buffer.data, i64(s.cache_pcm_frames * s.channels), .none, &d.rng)
				d.config.data_callback(d, nil, s.client_buffer.data, s.cache_pcm_frames)
			}
			s.cache_pcm_frames = 0
		}
		if res.pcm_frames_in == 0 && res.pcm_frames_out == 0 {
			break
		}
	}
}

fn (d &Device) process_playback(output &void, pcm_frames int) {
	s := &d.playback
	out_bytes :: pcm_frame_bytes(s.internal_format, s.internal_channels)
	produced := 0
	for produced < pcm_frames {
		if s.cache_pos >= s.cache_pcm_frames {
			d.render_period()
		}
		to :: &u8(output) + isize(produced * out_bytes)
		from :: &s.f32_buffer[s.cache_pos * s.channels]
		res :: s.converter.process(from, s.cache_pcm_frames - s.cache_pos, to, pcm_frames - produced)
		s.cache_pos += res.pcm_frames_in
		produced += res.pcm_frames_out
		if res.pcm_frames_in == 0 && res.pcm_frames_out == 0 {
			silence_pcm(to, s.internal_format, i64((pcm_frames - produced) * s.internal_channels))
			break
		}
	}
}

// render_period renders a period of playback frames into `playback.f32_buffer` via the data callback.
fn (d &Device) render_period() {
	s := &d.playback
	count :: i64(d.period_pcm_frames * s.channels)
	input := &void(nil)
	if d.device_type == .duplex {
		c := &d.capture
		got :: d.duplex_ring.read(c.f32_buffer.data, d.period_pcm_frames)
		if got < d.period_pcm_frames {
			silence_f32(&c.f32_buffer[got * c.channels], i64((d.period_pcm_frames - got) * c.channels))
		}
		f32_to_pcm(c.client_buffer.data, c.format, c.f32_buffer.data, i64(d.period_pcm_frames * c.channels), .none, &d.rng)
		input = c.client_buffer.data
	}
	if s.format == .f32 {
		if !d.config.no_pre_silenced_output {
			silence_f32(s.f32_buffer.data, count)
		}
		d.config.data_callback(d, s.f32_buffer.data, input, d.period_pcm_frames)
	} else {
		if !d.config.no_pre_silenced_output {
			silence_pcm(s.client_buffer.data, s.format, count)
		}
		d.config.data_callback(d, s.client_buffer.data, input, d.period_pcm_frames)
		pcm_to_f32(s.f32_buffer.data, s.client_buffer.data, s.format, count)
	}
	apply_volume_f32(s.f32_buffer.data, count, d.master_volume)
	if !d.config.no_clip {
		clip_f32(s.f32_buffer.data, count)
	}
	s.cache_pcm_frames = d.period_pcm_frames
	s.cache_pos = 0
	d.pcm_frames_played += i64(d.period_pcm_frames)
}
