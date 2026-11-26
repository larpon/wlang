// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import math
$import async.atomic
$import time

pub enum SoundEvent {
	started // playback began
	stopped // playback stopped
	ended // source ended
	looped // source wrapped
	seeked
	fade_done // fade reached target volume
	loaded // asynchronous file is loaded
}

// SoundCallback is a callback for receiving events of a sound
pub alias SoundCallback = fn (user_data &void, sound &Sound, event SoundEvent)

// EngineProcessFn is called on *audio thread* with each block of mixed engine output
pub alias EngineProcessFn = fn (user_data &void, e &Engine, output &f32, pcm_frames int)

@[params]
pub struct EngineConfig {
	context          &Context = nil // `nil` auto selects between default backends
	device           &Device = nil
	no_device        bool
	channels         int
	sample_rate      int
	period_ms        int = c_default_period_ms
	playback_device  string // device id (empty for default device)
	listener_count   int = 1
	resource_manager &ResourceManager = nil // shared resource manager or `nil`
	no_threading     bool // resource manager jobs run on *audio thread*
	no_auto_start    bool
	volume           f32 = f32(1.0)
	algorithm        ResampleAlgorithm = .linear
	on_process       EngineProcessFn = nil
	user_data        &void
	allocator        mem.Allocator
}

pub struct Engine {
	config         EngineConfig
	graph          &NodeGraph
	device         &Device
	owns_device    bool
	resources      &ResourceManager
	owns_resources bool
	listeners      [c_max_listeners]Listener
	listener_count int
	sounds         []&Sound
	volume         f32 = f32(1.0)
	allocator      mem.Allocator
}

// new_engine returns a heap allocated engine of `cfg`.
// NOTE: The engine auto-starts unless `no_auto_start` is `true`
pub fn new_engine(cfg EngineConfig) !&Engine {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	if cfg.listener_count < 1 || cfg.listener_count > c_max_listeners {
		return error('audio: unsupported listener count ${cfg.listener_count}'@error)
	}
	e := &Engine{
		config:         EngineConfig{
			...cfg
			allocator: alloc
		}
		graph:          nil
		device:         cfg.device
		resources:      cfg.resource_manager
		listener_count: cfg.listener_count
		sounds:         []&Sound{@allocator: alloc}
		volume:         cfg.volume
		allocator:      alloc
		@allocator:     alloc
	}
	for i in 0..c_max_listeners {
		e.listeners[i] = Listener{}
	}
	channels := if cfg.channels > 0 { cfg.channels } else { c_default_channels }
	rate := if cfg.sample_rate > 0 { cfg.sample_rate } else { c_default_sample_rate }
	if !cfg.no_device && e.device == nil {
		dev_cfg :: DeviceConfig{
			device_type:        .playback
			sample_rate:        cfg.sample_rate
			period_ms:          cfg.period_ms
			playback:           DeviceStreamConfig{
				format:    .f32
				channels:  cfg.channels
				device_id: cfg.playback_device
			}
			data_callback:      fn(d &Device, output &void, input &void, pcm_frames int) {
				(&Engine(d.user_data)).read(&f32(output), pcm_frames)
			}
			user_data:          e
			resample_algorithm: cfg.algorithm
		}
		if cfg.context != nil {
			e.device = cfg.context.new_device(dev_cfg) or {
				e.sounds.free()
				alloc.free(e)
				return err
			}
		} else {
			e.device = new_device(dev_cfg) or {
				e.sounds.free()
				alloc.free(e)
				return err
			}
		}
		e.owns_device = true
	}
	if e.device != nil {
		channels = e.device.playback.channels
		rate = e.device.sample_rate
	}
	e.graph = new_node_graph(channels: channels, sample_rate: rate, allocator: alloc) or {
		e.free()
		return err
	}
	if e.resources == nil {
		e.resources = new_resource_manager(
			channels:     channels
			sample_rate:  rate
			no_threading: cfg.no_threading
			algorithm:    cfg.algorithm
			allocator:    alloc
		) or {
			e.free()
			return err
		}
		e.owns_resources = true
	}
	if e.owns_device && !cfg.no_auto_start {
		e.device.start() or {
			e.free()
			return err
		}
	}
	return e
}

// free frees `e` and all sounds after it stops the device.
pub fn (e &Engine) free() {
	if e.owns_device && e.device != nil {
		e.device.stop() or {}
	}
	for e.sounds.len > 0 {
		e.sounds[e.sounds.len - 1].free()
	}
	if e.graph != nil {
		e.graph.free()
	}
	if e.owns_resources && e.resources != nil {
		e.resources.free()
	}
	if e.owns_device && e.device != nil {
		e.device.free()
	}
	alloc :: e.allocator
	e.sounds.free()
	alloc.free(e)
}

// start starts the device of `e`.
pub fn (e &Engine) start() ! {
	if e.device != nil {
		e.device.start()!
	}
}

// stop stops the device of `e`.
pub fn (e &Engine) stop() ! {
	if e.device != nil {
		e.device.stop()!
	}
}

// pump pumps `e` for `duration` so it plays and returns `false` if device stopped. Call `pump` in the main loop instead
// of sleeping. This can be useful so engine can play without threads on the VM and `jit`.
pub fn (e &Engine) pump(duration time.Duration) bool {
	if e.device == nil {
		time.sleep(duration)
		return true
	}
	return e.device.pump(duration)
}

// read reads and mixes `pcm_frames` frames of all sounds into `dst` as interleaved `f32` of the engine channel count.
// read is called by the device thread. With no device the program can call it to render sound.
pub fn (e &Engine) read(dst &f32, pcm_frames int) {
	if !e.resources.has_worker {
		e.resources.process_jobs()
	}
	e.graph.read(dst, pcm_frames)
	apply_volume_f32(dst, i64(pcm_frames * e.graph.channels), e.volume)
	if e.config.on_process != nil {
		e.config.on_process(e.config.user_data, e, dst, pcm_frames)
	}
	e.update_sound_states()
}

fn (e &Engine) update_sound_states() {
	e.graph.lock()
	for s in e.sounds {
		playing :: s.node.is_playing() && s.node.local_time > 0
		if playing != s.was_playing {
			s.was_playing = playing
			s.emit(if playing { .started } else { .stopped })
		}
	}
	e.graph.unlock()
}

// get_graph returns the node graph of `e` to add custom nodes and effects.
pub fn (e &Engine) get_graph() &NodeGraph {
	return e.graph
}

// get_endpoint returns the endpoint node whose output goes to the device.
pub fn (e &Engine) get_endpoint() &Node {
	return e.graph.endpoint
}

// get_device returns the device of `e`, or `nil`.
pub fn (e &Engine) get_device() &Device {
	return e.device
}

// get_resource_manager returns the resource manager of `e`.
pub fn (e &Engine) get_resource_manager() &ResourceManager {
	return e.resources
}

// get_channels returns the channel count of the engine output.
pub fn (e &Engine) get_channels() int {
	return e.graph.channels
}

// get_sample_rate returns the sample rate of the engine.
pub fn (e &Engine) get_sample_rate() int {
	return e.graph.sample_rate
}

// get_time returns the engine time in frames.
pub fn (e &Engine) get_time() i64 {
	return e.graph.time
}

// get_time_ms returns the engine time in milliseconds.
pub fn (e &Engine) get_time_ms() i64 {
	return e.graph.time * 1000 / i64(e.graph.sample_rate)
}

// set_time sets engine time to `pcm_frames`.
pub fn (e &Engine) set_time(pcm_frames i64) {
	e.graph.set_time(pcm_frames)
}

// set_volume sets master volume.
pub fn (e &Engine) set_volume(volume f32) {
	e.volume = volume
}

// get_volume returns the master volume.
pub fn (e &Engine) get_volume() f32 {
	return e.volume
}

// set_gain_db sets master volume to `db` decibels.
pub fn (e &Engine) set_gain_db(db f32) {
	e.volume = db_to_linear(db)
}

// ms_to_pcm_frames returns the frames of `ms` milliseconds at the engine rate.
pub fn (e &Engine) ms_to_pcm_frames(ms i64) i64 {
	return ms * i64(e.graph.sample_rate) / 1000
}

// listener returns listener `index`.
pub fn (e &Engine) listener(index int) &Listener {
	return &e.listeners[index]
}

// get_listener_count returns the listener count.
pub fn (e &Engine) get_listener_count() int {
	return e.listener_count
}

// set_listener_position sets position of listener `index` to `position`.
pub fn (e &Engine) set_listener_position(index int, position Vec3) {
	e.listeners[index].position = position
}

// set_listener_direction sets facing direction of listener `index` to `direction`.
pub fn (e &Engine) set_listener_direction(index int, direction Vec3) {
	e.listeners[index].direction = direction
}

// set_listener_velocity sets velocity of listener `index` for doppler.
pub fn (e &Engine) set_listener_velocity(index int, velocity Vec3) {
	e.listeners[index].velocity = velocity
}

// set_listener_world_up sets up direction of listener `index`.
pub fn (e &Engine) set_listener_world_up(index int, up Vec3) {
	e.listeners[index].world_up = up
}

// set_listener_cone sets hearing cone of listener `index`.
pub fn (e &Engine) set_listener_cone(index int, cone Cone) {
	e.listeners[index].cone = cone
}

// set_listener_enabled sets whether spatialization is enabled for listener `index`.
pub fn (e &Engine) set_listener_enabled(index int, enabled bool) {
	e.listeners[index].enabled = enabled
}

// find_closest_listener returns the index of the listener closest to `position`.
pub fn (e &Engine) find_closest_listener(position Vec3) int {
	best := 0
	best_distance := f32(3.4e38)
	for i in 0..e.listener_count {
		d :: e.listeners[i].position.sub(position).length()
		if d < best_distance {
			best_distance = d
			best = i
		}
	}
	return best
}

@[params]
pub struct SoundConfig {
	stream            bool // decode on the job thread during playback for long files
	decode            bool // decode to PCM in memory once for short sounds played often
	async             bool // decode in the background and play the frames decoded so far
	looping           bool
	no_pitch          bool // no resampler and `set_pitch` has no effect
	no_spatialization bool
	group             &Sound = nil // group to output to or `nil` for the engine endpoint
	no_attachment     bool // not attached to anything for custom routing
	channels          int // output channels or `0` for the engine channel count
	volume            f32 = f32(1.0)
	pan               f32
	pitch             f32 = f32(1.0)
	range_begin       i64
	range_end         i64 = -1
	loop_begin        i64
	loop_end          i64 = -1
	callback          SoundCallback = nil
	user_data         &void
	label             string
}

// Sound represents an audio source. Sound can both individual sounds or a group that mix other sounds.
pub struct Sound {
	engine              &Engine
	node                &Node
	config              SoundConfig
	is_group            bool
	source              &DataSource
	owned_source        DataSource // source produced by the sounds itself
	buffer              &DataBuffer
	cursor              &BufferCursor
	stream              &DataStream
	reader              &SourceReader
	spatializer         Spatializer
	is_spatialized      bool
	fader               Fader
	gainer              Gainer
	panner              Panner
	pitch               f32 = f32(1.0)
	volume              f32 = f32(1.0)
	pinned_listener     int = -1
	listener_index      int
	end_flag            u32
	was_playing         bool
	was_fading          bool
	is_inlined          bool
	pending_fade_at     i64 = -1 // engine time
	pending_fade_length i64
	work                []f32
}

// new_sound_from_file returns a sound of the file at `path` loaded by the resource manager.
pub fn (e &Engine) new_sound_from_file(path string, cfg SoundConfig) !&Sound {
	return e.new_sound_of(path, []u8{}, false, cfg)
}

// new_sound_from_memory returns a sound of encoded `data` loaded by the resource manager. `data` is copied, sounds
// of same `name` share decoded data like sounds of same file path.
pub fn (e &Engine) new_sound_from_memory(name string, data []u8, cfg SoundConfig) !&Sound {
	return e.new_sound_of(name, data, true, cfg)
}

fn (e &Engine) new_sound_of(path string, data []u8, is_in_memory bool, cfg SoundConfig) !&Sound {
	s := e.alloc_sound(cfg, false)
	if cfg.stream {
		if is_in_memory {
			s.stream = e.resources.new_stream_from_memory(data, cfg.looping) or {
				e.allocator.free(s)
				return err
			}
		} else {
			s.stream = e.resources.new_stream(path, cfg.looping) or {
				e.allocator.free(s)
				return err
			}
		}
		s.owned_source = s.stream.data_source()
	} else {
		load_cfg :: LoadConfig{
			decode:    cfg.decode || cfg.async
			async:     cfg.async
			on_ready:  if cfg.async { sound_loaded } else { nil }
			user_data: s
		}
		if is_in_memory {
			s.buffer = e.resources.load_buffer_from_memory(path, data, load_cfg) or {
				e.allocator.free(s)
				return err
			}
		} else {
			s.buffer = e.resources.load_buffer(path, load_cfg) or {
				e.allocator.free(s)
				return err
			}
		}
		s.cursor = s.buffer.new_cursor() or {
			e.resources.release_buffer(s.buffer)
			e.allocator.free(s)
			return err
		}
		s.owned_source = s.cursor.data_source()
	}
	s.source = &s.owned_source
	e.init_sound(s) or {
		s.release_resources()
		e.allocator.free(s)
		return err
	}
	return s
}

fn sound_loaded(user_data &void, b &DataBuffer) {
	s := &Sound(user_data)
	s.emit(.loaded)
}

// new_sound_from_data_source returns a sound that plays `source`. `source` must outlive the sound.
pub fn (e &Engine) new_sound_from_data_source(source &DataSource, cfg SoundConfig) !&Sound {
	s := e.alloc_sound(cfg, false)
	s.source = source
	e.init_sound(s) or {
		e.allocator.free(s)
		return err
	}
	return s
}

// new_sound_copy returns a copy of the sound of the same file as `other`.
// NOTE: the returned copy shares decoded data of `other`
pub fn (e &Engine) new_sound_copy(other &Sound, cfg SoundConfig) !&Sound {
	if other.buffer == nil {
		return error('audio: only sounds of files not streamed can be copied')
	}
	s := e.alloc_sound(cfg, false)
	e.resources.mutex.lock()
	other.buffer.refs++
	e.resources.mutex.unlock()
	s.buffer = other.buffer
	s.cursor = s.buffer.new_cursor() or {
		e.resources.release_buffer(s.buffer)
		e.allocator.free(s)
		return err
	}
	s.owned_source = s.cursor.data_source()
	s.source = &s.owned_source
	e.init_sound(s) or {
		s.release_resources()
		e.allocator.free(s)
		return err
	}
	return s
}

// new_sound_group returns a group. A group is a bus that mixes the sounds attached to it and applies its own volume,
// pan, fades, spatialization and effects. Groups can nest.
pub fn (e &Engine) new_sound_group(cfg SoundConfig) !&Sound {
	s := e.alloc_sound(SoundConfig{
		...cfg
		no_spatialization: true
	}, true)
	e.init_sound(s) or {
		e.allocator.free(s)
		return err
	}
	return s
}

// play_sound plays file at `path` *once* in `group`, or at endpoint if `group` is `nil`.
// NOTE: Oneshot. The sound frees itself after it ends
pub fn (e &Engine) play_sound(path string, group &Sound) ! {
	e.free_inlined_sounds()
	s := e.new_sound_from_file(path, decode: true, group: group, no_spatialization: true)!
	s.is_inlined = true
	s.start()
}

// play_sound_from_memory plays encoded `data` shared under `name` *once* in `group`, or at endpoint if `group` is
// `nil`. `data` is copied.
// NOTE: Oneshot. The sound frees itself after it ends
pub fn (e &Engine) play_sound_from_memory(name string, data []u8, group &Sound) ! {
	e.free_inlined_sounds()
	s := e.new_sound_from_memory(name, data, decode: true, group: group, no_spatialization: true)!
	s.is_inlined = true
	s.start()
}

// free_inlined_sounds frees the sounds of `play_sound` that ended.
fn (e &Engine) free_inlined_sounds() {
	for i := e.sounds.len - 1; i >= 0; i-- {
		s := e.sounds[i]
		if s.is_inlined && s.has_ended() {
			s.free()
		}
	}
}

fn (e &Engine) alloc_sound(cfg SoundConfig, is_group bool) &Sound {
	return &Sound{
		engine:     e
		node:       nil
		config:     cfg
		is_group:   is_group
		source:     nil
		buffer:     nil
		cursor:     nil
		stream:     nil
		reader:     nil
		pitch:      cfg.pitch
		volume:     cfg.volume
		@allocator: e.allocator
	}
}

fn (e &Engine) init_sound(s &Sound) ! {
	cfg :: s.config
	g := e.graph
	channels_out :: if cfg.channels > 0 { cfg.channels } else { g.channels }
	channels_in := channels_out
	if !s.is_group {
		fmt :: s.source.format()
		channels_in = fmt.channels
		s.source.range_begin = cfg.range_begin
		s.source.range_end = cfg.range_end
		s.source.loop_begin = cfg.loop_begin
		s.source.loop_end = cfg.loop_end
		// streams loop seamlessly by themselves
		s.source.looping = cfg.looping && s.stream == nil
		s.reader = new_source_reader(
			source_format: fmt
			channels_out:  channels_in
			rate_out:      g.sample_rate
			pitch:         !cfg.no_pitch
			algorithm:     e.config.algorithm
			allocator:     e.allocator
		)!
	}
	s.spatializer = make_spatializer(channels_in: channels_in, channels_out: channels_out) or {
		if s.reader != nil {
			s.reader.free()
		}
		return err
	}
	s.is_spatialized = !cfg.no_spatialization
	s.fader = Fader{
		channels: channels_out
	}
	s.gainer = make_gainer(channels_out, g.sample_rate / 200)
	s.gainer.gains[0] = cfg.volume
	s.gainer.set_gain(cfg.volume)
	s.gainer.ramp_pos = s.gainer.smooth_pcm_frames
	s.panner = Panner{
		channels: channels_out
		pan:      cfg.pan
	}
	s.work = []f32{len: c_block_pcm_frames * channels_in, @allocator: e.allocator}
	node_cfg := NodeConfig{
		input_bus_count: if s.is_group { 1 } else { 0 }
		user_data:       s
		initial_state:   .stopped
		label:           cfg.label
		metering:        true
		process:         sound_process
	}
	node_cfg.input_channels[0] = channels_out
	node_cfg.output_channels[0] = channels_out
	if s.is_group {
		node_cfg.initial_state = .started
	}
	s.node = g.new_node(node_cfg) or {
		if s.reader != nil {
			s.reader.free()
		}
		s.work.free()
		return err
	}
	if !cfg.no_attachment {
		target :: if cfg.group != nil { cfg.group.node } else { g.endpoint }
		s.node.attach(target) or {
			s.node.free()
			if s.reader != nil {
				s.reader.free()
			}
			s.work.free()
			return err
		}
	}
	g.lock()
	e.sounds << s
	g.unlock()
}

// sound_process processes ("renders") one block of a sound or group on the audio thread.
fn sound_process(n &Node, inputs &&f32, outputs &&f32, pcm_frames int) {
	s := &Sound(n.user_data)
	e := s.engine
	out := outputs[0]
	src := s.work.data
	if s.is_group {
		src = inputs[0]
	} else {
		pitch :: f64(s.pitch) * (if s.is_spatialized { f64(s.spatializer.doppler_pitch) } else { 1.0 })
		r :: s.reader.read(s.source, s.work.data, pcm_frames, pitch)
		if r.pcm_frames < pcm_frames {
			silence_f32(&s.work[r.pcm_frames * s.reader.channels_out], i64((pcm_frames - r.pcm_frames) * s.reader.channels_out))
		}
		if r.looped {
			s.emit(.looped)
		}
		if r.at_end {
			atomic.store_u32(&s.end_flag, u32(1))
			n.state = .stopped
			s.emit(.ended)
		}
	}
	if s.is_spatialized {
		index :: if s.pinned_listener >= 0 {
			s.pinned_listener
		} else {
			e.find_closest_listener(s.spatializer.position)
		}
		s.listener_index = index
		s.spatializer.process(&e.listeners[index], out, src, pcm_frames)
	} else {
		s.spatializer.converter.process(out, src, pcm_frames)
	}
	if s.pending_fade_at >= 0 && e.graph.time + i64(pcm_frames) > s.pending_fade_at {
		late :: if e.graph.time > s.pending_fade_at { e.graph.time - s.pending_fade_at } else { i64(0) }
		s.fader.set_fade(f32(-1.0), f32(0.0), s.pending_fade_length - late)
		s.pending_fade_at = -1
	}
	fading :: s.fader.is_fading()
	s.fader.process(out, out, pcm_frames)
	if fading && !s.fader.is_fading() {
		s.emit(.fade_done)
	}
	s.gainer.process(out, out, pcm_frames)
	s.panner.process(out, out, pcm_frames)
}

fn (s &Sound) emit(event SoundEvent) {
	if s.config.callback != nil {
		s.config.callback(s.config.user_data, s, event)
	}
}

fn (s &Sound) release_resources() {
	e := s.engine
	if s.cursor != nil {
		s.cursor.free()
	}
	if s.buffer != nil {
		e.resources.release_buffer(s.buffer)
	}
	if s.stream != nil {
		e.resources.free_stream(s.stream)
	}
}

// free frees `s` after `s` is deattached. If Sound is a sound group, the group sounds are detached.
pub fn (s &Sound) free() {
	e := s.engine
	g := e.graph
	g.lock()
	for i, other in e.sounds {
		if other == s {
			e.sounds.delete(i)
			break
		}
	}
	g.unlock()
	s.node.free()
	if s.reader != nil {
		s.reader.free()
	}
	s.release_resources()
	s.work.free()
	e.allocator.free(s)
}

// get_node returns the graph node of `s` to route it through effect nodes.
pub fn (s &Sound) get_node() &Node {
	return s.node
}

// attach_to attaches the output of `s` to input bus 0 of group node or effect node `target`.
pub fn (s &Sound) attach_to(target &Node) ! {
	s.node.attach(target)!
}

// start starts playback at the start time if one is set.
pub fn (s &Sound) start() {
	if s.has_ended() {
		s.seek(s.source.range_begin) or {}
	}
	if s.node.start_time >= 0 {
		s.node.state = .started
	} else {
		s.node.set_state(.started)
	}
}

// stop stops playback now.
pub fn (s &Sound) stop() {
	s.node.set_state(.stopped)
}

// stop_with_fade stops `s` after it fades out over `pcm_frames` frames.
pub fn (s &Sound) stop_with_fade(pcm_frames i64) {
	s.fader.set_fade(f32(-1.0), f32(0.0), pcm_frames)
	s.node.set_stop_time(s.engine.graph.time + pcm_frames)
}

// stop_with_fade_ms stops `s` after it fades out over `ms` milliseconds.
pub fn (s &Sound) stop_with_fade_ms(ms i64) {
	s.stop_with_fade(s.engine.ms_to_pcm_frames(ms))
}

// is_playing returns `true` if `s` is started and its start time has passed.
pub fn (s &Sound) is_playing() bool {
	return s.node.is_playing()
}

// has_ended returns `true` if the source of `s` ended.
pub fn (s &Sound) has_ended() bool {
	return atomic.load_u32(&s.end_flag) == u32(1)
}

// set_start_time sets start of `s` to engine time `pcm_frames`.
pub fn (s &Sound) set_start_time(pcm_frames i64) {
	s.node.start_time = pcm_frames
}

// set_start_time_ms sets start of `s` to engine time `ms` milliseconds.
pub fn (s &Sound) set_start_time_ms(ms i64) {
	s.set_start_time(s.engine.ms_to_pcm_frames(ms))
}

// set_stop_time sets stop of `s` to engine time `pcm_frames`.
pub fn (s &Sound) set_stop_time(pcm_frames i64) {
	s.node.set_stop_time(pcm_frames)
}

// set_stop_time_ms sets stop of `s` to engine time `ms` milliseconds.
pub fn (s &Sound) set_stop_time_ms(ms i64) {
	s.set_stop_time(s.engine.ms_to_pcm_frames(ms))
}

// set_stop_time_with_fade sets stop of `s` to engine time `pcm_frames` after a fade out over `fade_pcm_frames` frames.
pub fn (s &Sound) set_stop_time_with_fade(pcm_frames i64, fade_pcm_frames i64) {
	s.node.set_stop_time(pcm_frames)
	s.pending_fade_length = fade_pcm_frames
	s.pending_fade_at = pcm_frames - fade_pcm_frames
}

// set_fade sets a fade from `volume_begin` to `volume_end` over `pcm_frames` frames.
// A negative `volume_begin` starts at the current fade volume.
pub fn (s &Sound) set_fade(volume_begin f32, volume_end f32, pcm_frames i64) {
	s.fader.set_fade(volume_begin, volume_end, pcm_frames)
}

// set_fade_ms sets a fade from `volume_begin` to `volume_end` over `ms` milliseconds.
pub fn (s &Sound) set_fade_ms(volume_begin f32, volume_end f32, ms i64) {
	s.set_fade(volume_begin, volume_end, s.engine.ms_to_pcm_frames(ms))
}

// get_fade_volume returns the current volume of the fader.
pub fn (s &Sound) get_fade_volume() f32 {
	return s.fader.current_volume()
}

// set_volume sets volume to linear `volume` using a ramp.
pub fn (s &Sound) set_volume(volume f32) {
	s.volume = volume
	s.gainer.set_gain(volume)
}

// get_volume returns the volume.
pub fn (s &Sound) get_volume() f32 {
	return s.volume
}

// set_volume_db sets volume to `db` decibels using a ramp.
pub fn (s &Sound) set_volume_db(db f32) {
	s.set_volume(db_to_linear(db))
}

// set_pan sets pan to a value from -1.0 for left to 1.0 for right.
pub fn (s &Sound) set_pan(pan f32) {
	s.panner.pan = pan
}

// get_pan returns the pan.
pub fn (s &Sound) get_pan() f32 {
	return s.panner.pan
}

// set_pan_mode sets pan mode to balance or pan.
pub fn (s &Sound) set_pan_mode(mode PanMode) {
	s.panner.mode = mode
}

// set_pitch sets `pitch`.
// NOTE: Pitches of `2.0` results in one octave up AND tempo change
pub fn (s &Sound) set_pitch(pitch f32) {
	if pitch > f32(0.0) {
		s.pitch = pitch
	}
}

// get_pitch returns the current pitch.
pub fn (s &Sound) get_pitch() f32 {
	return s.pitch
}

// set_looping sets whether `s` loops.
pub fn (s &Sound) set_looping(looping bool) {
	if s.stream != nil {
		s.stream.set_looping(looping)
	} else if s.source != nil {
		s.source.set_looping(looping)
	}
	s.config.looping = looping
}

// is_looping returns `true` if `s` is looping.
pub fn (s &Sound) is_looping() bool {
	return s.config.looping
}

// set_loop_points sets loop points so looping wraps from frame `end` to frame `begin`.
// An `end` of `-1` is the end of the range.
pub fn (s &Sound) set_loop_points(begin i64, end i64) ! {
	if s.source == nil {
		return error('audio: a group has no loop points')
	}
	s.source.set_loop_points(begin, end)!
}

// set_range sets playback range to frames `begin`..`end`. An `end` of `-1` is the end of the source.
pub fn (s &Sound) set_range(begin i64, end i64) ! {
	if s.source == nil {
		return error('audio: a group has no range')
	}
	s.engine.graph.lock()
	defer {
		s.engine.graph.unlock()
	}
	s.source.set_range(begin, end)!
}

// seek seeks to frame `pcm_frame` of the source with sample accuracy.
pub fn (s &Sound) seek(pcm_frame i64) ! {
	if s.source == nil {
		return error('audio: a group can not seek')
	}
	s.engine.graph.lock()
	s.source.seek(pcm_frame) or {
		s.engine.graph.unlock()
		return err
	}
	s.reader.reset()
	atomic.store_u32(&s.end_flag, u32(0))
	s.engine.graph.unlock()
	s.emit(.seeked)
}

// seek_seconds seeks to `seconds` into the source.
pub fn (s &Sound) seek_seconds(seconds f64) ! {
	s.seek(i64(seconds * f64(s.source.format().sample_rate)))!
}

// get_cursor returns play position in frames of the source.
pub fn (s &Sound) get_cursor() i64 {
	return if s.source == nil { 0 } else { s.source.cursor() }
}

// get_cursor_seconds returns play position in seconds.
pub fn (s &Sound) get_cursor_seconds() f64 {
	if s.source == nil {
		return 0.0
	}
	return f64(s.source.cursor()) / f64(s.source.format().sample_rate)
}

// get_length returns length in frames of the source, or `-1` if unknown.
pub fn (s &Sound) get_length() i64 {
	return if s.source == nil { -1 } else { s.source.length() }
}

// get_length_seconds returns length in seconds, or a negative value if unknown.
pub fn (s &Sound) get_length_seconds() f64 {
	if s.source == nil {
		return -1.0
	}
	return f64(s.source.length()) / f64(s.source.format().sample_rate)
}

// get_data_format returns format of the source, or format of the output for groups.
pub fn (s &Sound) get_data_format() DataFormat {
	if s.source == nil {
		return DataFormat{
			channels:    s.node.output_channels(0)
			sample_rate: s.engine.graph.sample_rate
		}
	}
	return s.source.format()
}

// get_time returns the frames `s` has played.
pub fn (s &Sound) get_time() i64 {
	return s.node.local_time
}

// peak returns the peak of channel `ch` of the output in the last block.
// peak is useful for rendering meters.
pub fn (s &Sound) peak(ch int) f32 {
	return s.node.peak(ch)
}

// is_loaded returns `true` if the file of `s` is loaded. Streams and groups always return `true`.
pub fn (s &Sound) is_loaded() bool {
	return s.buffer == nil || s.buffer.state() == .ready
}

// wait_loaded waits until the file of `s` is loaded.
pub fn (s &Sound) wait_loaded() ! {
	if s.buffer != nil {
		s.buffer.wait()!
	}
}

// set_callback sets callback of the events of `s`.
pub fn (s &Sound) set_callback(callback SoundCallback, user_data &void) {
	s.config.user_data = user_data
	s.config.callback = callback
}

// set_spatialization_enabled sets whether 3D spatialization is enabled.
pub fn (s &Sound) set_spatialization_enabled(enabled bool) {
	s.is_spatialized = enabled
}

// is_spatialization_enabled returns `true` if `s` is spatialized.
pub fn (s &Sound) is_spatialization_enabled() bool {
	return s.is_spatialized
}

// set_pinned_listener sets pinned listener to `index`, resulting in only `s` "hearing".
// `index` of `-1` is the closest listener.
pub fn (s &Sound) set_pinned_listener(index int) {
	s.pinned_listener = index
}

// get_listener_index returns the last listener that "heard" `s`.
pub fn (s &Sound) get_listener_index() int {
	return s.listener_index
}

// TODO: move/use VecX types via math.vec

// set_position sets position of `s` to `position`.
pub fn (s &Sound) set_position(position Vec3) {
	s.spatializer.position = position
}

// get_position returns position of `s`.
pub fn (s &Sound) get_position() Vec3 {
	return s.spatializer.position
}

// set_direction sets direction `s` and its cone face to `direction`.
pub fn (s &Sound) set_direction(direction Vec3) {
	s.spatializer.direction = direction
}

// set_velocity sets velocity of `s` for doppler.
pub fn (s &Sound) set_velocity(velocity Vec3) {
	s.spatializer.velocity = velocity
}

// set_positioning sets positioning to world or listener relative positions.
pub fn (s &Sound) set_positioning(positioning Positioning) {
	s.spatializer.config.positioning = positioning
}

// set_attenuation_model sets how the volume falls with distance.
pub fn (s &Sound) set_attenuation_model(model AttenuationModel) {
	s.spatializer.config.attenuation_model = model
}

// set_rolloff sets how fast the volume falls with distance.
pub fn (s &Sound) set_rolloff(rolloff f32) {
	s.spatializer.config.rolloff = rolloff
}

// set_min_gain sets lowest distance gain.
pub fn (s &Sound) set_min_gain(gain f32) {
	s.spatializer.config.min_gain = gain
}

// set_max_gain sets highest distance gain.
pub fn (s &Sound) set_max_gain(gain f32) {
	s.spatializer.config.max_gain = gain
}

// set_min_distance sets distance the attenuation starts at.
pub fn (s &Sound) set_min_distance(distance f32) {
	s.spatializer.config.min_distance = distance
}

// set_max_distance sets distance the attenuation stops at.
pub fn (s &Sound) set_max_distance(distance f32) {
	s.spatializer.config.max_distance = distance
}

// set_cone sets cone of `s`.
pub fn (s &Sound) set_cone(cone Cone) {
	s.spatializer.config.cone = cone
}

// set_doppler_factor sets scale of the doppler effect. A `factor` of `0.0` disables it.
pub fn (s &Sound) set_doppler_factor(factor f32) {
	s.spatializer.config.doppler_factor = factor
}

// set_directional_attenuation_factor sets scale of the panning by direction. A `factor` of `0.0` disables it.
pub fn (s &Sound) set_directional_attenuation_factor(factor f32) {
	s.spatializer.config.directional_attenuation_factor = factor
}

// distance_to_listener returns the distance between `s` and its listener.
pub fn (s &Sound) distance_to_listener() f32 {
	return s.spatializer.position.sub(s.engine.listeners[s.listener_index].position).length()
}

// angle_to_listener returns the angle in radians between the direction of `s` and its listener.
pub fn (s &Sound) angle_to_listener() f32 {
	to :: s.engine.listeners[s.listener_index].position.sub(s.spatializer.position).normalize()
	return f32(math.acos(f64(clampf(s.spatializer.direction.normalize().dot(to), f32(-1.0), f32(1.0)))))
}
