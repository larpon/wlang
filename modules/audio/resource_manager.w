// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os
$import time
$import async
$import async.atomic

c_load_chunk_pcm_frames :: 16384 // frames decoded per step of an async load

// ResourceState is load state of `DataBuffer`.
pub enum ResourceState {
	loading
	ready
	failed
}

@[params]
pub struct ResourceManagerConfig {
	channels         int // `0` keeps channel count of each file
	sample_rate      int // `0` keeps sample rate of each file
	no_threading     bool // run jobs in `process_jobs` instead of a job thread
	stream_page_ms   int = 1000 // decoded ahead of stream play position
	algorithm        ResampleAlgorithm = .linear
	decoder_backends []DecodingBackend
	allocator        mem.Allocator
}

@[params]
pub struct LoadConfig {
	decode    bool // keep decoded PCM in memory instead of encoded file
	async     bool // decode on job thread and play frames decoded so far
	on_ready  fn (user_data &void, b &DataBuffer) = nil // called on *job thread* after load ends or fails
	user_data &void
}

// DataBuffer is an encoded or decoded file in memory.
// NOTE: All sounds with same path share one `DataBuffer`
pub struct DataBuffer {
	manager            &ResourceManager
	path               string
	key                string
	refs               int
	state_value        u32
	is_decoded         bool
	encoded            []u8
	channels           int
	sample_rate        int
	pcm_frames         i64 // `-1` if unknown
	pcm                []f32
	decoded_pcm_frames u64
	decoder            &Decoder // while decoding
	error_msg          string
	on_ready           fn (user_data &void, b &DataBuffer) = nil
	user_data          &void
}

// DataStream decodes a long file ahead of playback on job thread.
pub struct DataStream {
	manager      &ResourceManager
	decoder      &Decoder
	encoded      []u8 // data of a stream of memory, empty for a file
	ring         &RingBuffer
	scratch      []f32
	channels     int
	sample_rate  int
	length       i64
	is_looping   bool
	read_cursor  i64
	seek_target  i64 // `-1` if no seek is pending
	seek_pending u32
	end_reached  u32
	mutex        async.Mutex
}

// ResourceManager loads, caches and streams audio files.
pub struct ResourceManager {
	config     ResourceManagerConfig
	buffers    []&DataBuffer
	streams    []&DataStream
	mutex      async.Mutex
	running    u32
	worker     thread
	has_worker bool
	allocator  mem.Allocator
}

// new_resource_manager returns a heap allocated `ResourceManager`.
// TODO: job threads currently only run on C backend
pub fn new_resource_manager(cfg ResourceManagerConfig) !&ResourceManager {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	rm := &ResourceManager{
		config:     ResourceManagerConfig{
			...cfg
			allocator: alloc
		}
		buffers:    []&DataBuffer{@allocator: alloc}
		streams:    []&DataStream{@allocator: alloc}
		mutex:      async.make_mutex(alloc)
		allocator:  alloc
		@allocator: alloc
	}

	$if @backend.c && !@os.wasm32_emcc {
		if !cfg.no_threading {
			atomic.store_u32(&rm.running, u32(1))
			rm.worker = spawn rm.run_jobs()
			rm.has_worker = true
		}
	} $else {
		rm.config.no_threading = true
	}
	return rm
}

// free frees `rm` and all its buffers and streams.
pub fn (rm &ResourceManager) free() {
	if rm.has_worker {
		atomic.store_u32(&rm.running, u32(0))
		rm.worker.wait()
	}
	for rm.buffers.len > 0 {
		b := rm.buffers[rm.buffers.len - 1]
		b.refs = 1
		rm.release_buffer(b)
	}
	for rm.streams.len > 0 {
		rm.free_stream(rm.streams[rm.streams.len - 1])
	}
	alloc :: rm.allocator
	rm.buffers.free()
	rm.streams.free()
	rm.mutex.destroy()
	alloc.free(rm)
}

// is_threaded returns `true` if a job thread runs the jobs.
pub fn (rm &ResourceManager) is_threaded() bool {
	return rm.has_worker
}

fn (rm &ResourceManager) run_jobs() {
	for atomic.load_u32(&rm.running) == u32(1) {
		if !rm.process_jobs() {
			time.sleep(2 * time.millisecond)
		}
	}
}

// process_jobs processes one step of all pending loads and stream refills and returns `true` if anything was processed.
// NOTE: call `process_jobs` from program if `no_threading` is `true`
pub fn (rm &ResourceManager) process_jobs() bool {
	did := false
	rm.mutex.lock()
	for b in rm.buffers {
		if b.state() == .loading {
			rm.decode_step(b)
			did = true
		}
	}
	for s in rm.streams {
		if s.fill() {
			did = true
		}
	}
	rm.mutex.unlock()
	return did
}

fn (rm &ResourceManager) decoder_config() DecoderConfig {
	return DecoderConfig{
		channels:    rm.config.channels
		sample_rate: rm.config.sample_rate
		algorithm:   rm.config.algorithm
		backends:    rm.config.decoder_backends
		allocator:   rm.allocator
	}
}

// load_buffer returns buffer of file at `path`. The file is loaded if no buffer of same path (and mode) exists.
// NOTE: release returned buffer with `release_buffer`
pub fn (rm &ResourceManager) load_buffer(path string, cfg LoadConfig) !&DataBuffer {
	return rm.load_buffer_of(path, []u8{}, false, cfg)
}

// load_buffer_from_memory returns buffer of encoded `data` shared under `name`. `data` is copied and decoded if no
// buffer of same name (and mode) exists.
// NOTE: release returned buffer with `release_buffer`
pub fn (rm &ResourceManager) load_buffer_from_memory(name string, data []u8, cfg LoadConfig) !&DataBuffer {
	return rm.load_buffer_of(name, data, true, cfg)
}

fn (rm &ResourceManager) load_buffer_of(path string, data []u8, is_in_memory bool, cfg LoadConfig) !&DataBuffer {
	alloc :: rm.allocator
	key :: '${path}|${cfg.decode}'@(alloc)
	rm.mutex.lock()
	for b in rm.buffers {
		if b.key == key {
			b.refs++
			rm.mutex.unlock()
			alloc.free(key.str)
			return b
		}
	}
	rm.mutex.unlock()
	b := &DataBuffer{
		manager:     rm
		path:        path.clone(alloc)
		key:         key
		refs:        1
		state_value: u32(ResourceState.loading)
		is_decoded:  cfg.decode
		decoder:     nil
		on_ready:    cfg.on_ready
		user_data:   cfg.user_data
		@allocator:  alloc
	}
	if is_in_memory {
		b.encoded = data.clone(alloc)
	}
	rm.open_buffer(b, is_in_memory, cfg) or {
		if b.encoded.len > 0 {
			b.encoded.free()
		}
		alloc.free(b.path.str)
		alloc.free(key.str)
		alloc.free(b)
		return err
	}
	rm.mutex.lock()
	rm.buffers << b
	rm.mutex.unlock()
	return b
}

// open_buffer reads the header of `b` and its frames now or on job thread. The encoded data of `b` is set if
// `is_in_memory`.
fn (rm &ResourceManager) open_buffer(b &DataBuffer, is_in_memory bool, cfg LoadConfig) ! {
	alloc :: rm.allocator
	if !cfg.decode {
		// keep encoded in memory so each sound decodes it on audio thread
		if !is_in_memory {
			b.encoded = os.read_bytes(b.path, alloc)!
		}
		d := new_decoder_from_memory(b.encoded, rm.decoder_config()) or {
			if !is_in_memory {
				b.encoded.free()
				b.encoded = []u8{}
			}
			return err
		}
		b.channels = d.output.channels
		b.sample_rate = d.output.sample_rate
		b.pcm_frames = d.length()
		d.free()
		b.finish(.ready)
		return
	}
	// the encoded data of a decoded buffer lives until decoding ends
	d := if is_in_memory {
		new_decoder_from_memory(b.encoded, rm.decoder_config())!
	} else {
		new_decoder_from_file(b.path, rm.decoder_config())!
	}
	b.channels = d.output.channels
	b.sample_rate = d.output.sample_rate
	b.pcm_frames = d.length()
	if b.pcm_frames < 0 || !cfg.async || rm.config.no_threading && !cfg.async {
		all := d.decode_all() or {
			d.free()
			return err
		}
		d.free()
		b.release_encoded()
		b.pcm = all.data
		all.owns_data = false
		all.free()
		b.pcm_frames = i64(b.pcm.len / b.channels)
		atomic.store_u64(&b.decoded_pcm_frames, u64(b.pcm_frames))
		b.finish(.ready)
		return
	}
	b.pcm = []f32{len: int(b.pcm_frames) * b.channels, @allocator: alloc}
	b.decoder = d
}

// release_encoded frees the encoded data a decoded buffer keeps while it decodes.
fn (b &DataBuffer) release_encoded() {
	if b.is_decoded && b.encoded.len > 0 {
		b.encoded.free()
		b.encoded = []u8{}
	}
}

// decode_step decodes next chunk of asynchronously loading buffer.
fn (rm &ResourceManager) decode_step(b &DataBuffer) {
	done :: i64(atomic.load_u64(&b.decoded_pcm_frames))
	left :: b.pcm_frames - done
	chunk :: if left < i64(c_load_chunk_pcm_frames) { int(left) } else { c_load_chunk_pcm_frames }
	got :: if chunk > 0 { b.decoder.read_f32(&b.pcm[int(done) * b.channels], chunk) } else { 0 }
	atomic.store_u64(&b.decoded_pcm_frames, u64(done + i64(got)))
	if got < chunk || done + i64(got) >= b.pcm_frames {
		// stream shorter than header ends early
		b.pcm_frames = done + i64(got)
		b.decoder.free()
		b.decoder = nil
		b.release_encoded()
		b.finish(.ready)
	}
}

fn (b &DataBuffer) finish(state ResourceState) {
	atomic.store_u32(&b.state_value, u32(state))
	if b.on_ready != nil {
		b.on_ready(b.user_data, b)
	}
}

// state returns load state of `b`.
pub fn (b &DataBuffer) state() ResourceState {
	return ResourceState(int(atomic.load_u32(&b.state_value)))
}

// available_pcm_frames returns frames that can be played so far.
pub fn (b &DataBuffer) available_pcm_frames() i64 {
	if !b.is_decoded {
		return b.pcm_frames
	}
	return i64(atomic.load_u64(&b.decoded_pcm_frames))
}

// wait waits until `b` is loaded.
// NOTE: without job thread `wait` runs jobs on calling thread
pub fn (b &DataBuffer) wait() ! {
	for b.state() == .loading {
		if b.manager.has_worker {
			time.sleep(time.millisecond)
		} else {
			b.manager.process_jobs()
		}
	}
	if b.state() == .failed {
		return error('audio: loading `${b.path}` failed: ${b.error_msg}'@error)
	}
}

// release_buffer releases one reference of `b`. Last release frees `b`.
pub fn (rm &ResourceManager) release_buffer(b &DataBuffer) {
	rm.mutex.lock()
	b.refs--
	if b.refs > 0 {
		rm.mutex.unlock()
		return
	}
	for i, other in rm.buffers {
		if other == b {
			rm.buffers.delete(i)
			break
		}
	}
	rm.mutex.unlock()
	alloc :: rm.allocator
	if b.decoder != nil {
		b.decoder.free()
	}
	if b.is_decoded {
		b.pcm.free()
	}
	if b.encoded.len > 0 {
		b.encoded.free()
	}
	alloc.free(b.path.str)
	alloc.free(b.key.str)
	alloc.free(b)
}

pub struct BufferCursor {
	buffer  &DataBuffer
	cursor  i64
	decoder &Decoder // for encoded buffers
}

// new_cursor returns a heap allocated `BufferCursor` at start of `b`.
pub fn (b &DataBuffer) new_cursor() !&BufferCursor {
	alloc :: b.manager.allocator
	c := &BufferCursor{
		buffer:     b
		decoder:    nil
		@allocator: alloc
	}
	if !b.is_decoded {
		c.decoder = new_decoder_from_memory(b.encoded, b.manager.decoder_config()) or {
			alloc.free(c)
			return err
		}
	}
	return c
}

// free frees `c`.
pub fn (c &BufferCursor) free() {
	if c.decoder != nil {
		c.decoder.free()
	}
	c.buffer.manager.allocator.free(c)
}

// data_source returns `c` as a `DataSource`.
pub fn (c &BufferCursor) data_source() DataSource {
	return make_data_source(c, DataSourceVTable{
		read_:   fn(obj &void, dst &f32, pcm_frames int) int {
			c := &BufferCursor(obj)
			b :: c.buffer
			if c.decoder != nil {
				got :: c.decoder.read_f32(dst, pcm_frames)
				c.cursor += i64(got)
				return got
			}
			left :: b.available_pcm_frames() - c.cursor
			count :: if i64(pcm_frames) < left { pcm_frames } else { int(left) }
			if count <= 0 {
				return 0
			}
			copy_f32(dst, &b.pcm[int(c.cursor) * b.channels], i64(count * b.channels))
			c.cursor += i64(count)
			return count
		}
		seek_:   fn(obj &void, pcm_frame i64) bool {
			c := &BufferCursor(obj)
			if c.decoder != nil {
				c.decoder.seek(pcm_frame) or { return false }
			} else if pcm_frame > c.buffer.pcm_frames && c.buffer.state() != .loading {
				return false
			}
			c.cursor = pcm_frame
			return true
		}
		format_: fn(obj &void) DataFormat {
			b :: (&BufferCursor(obj)).buffer
			return DataFormat{
				channels:    b.channels
				sample_rate: b.sample_rate
			}
		}
		cursor_: fn(obj &void) i64 {
			return (&BufferCursor(obj)).cursor
		}
		length_: fn(obj &void) i64 {
			return (&BufferCursor(obj)).buffer.pcm_frames
		}
		busy_:   fn(obj &void) bool {
			return (&BufferCursor(obj)).buffer.state() == .loading
		}
	})
}

// new_stream returns a stream of file at `path`.
// NOTE: free returned stream with `free_stream`
pub fn (rm &ResourceManager) new_stream(path string, looping bool) !&DataStream {
	d := new_decoder_from_file(path, rm.decoder_config())!
	return rm.new_stream_of(d, []u8{}, looping)
}

// new_stream_from_memory returns a stream of encoded `data`. `data` is copied.
// NOTE: free returned stream with `free_stream`
pub fn (rm &ResourceManager) new_stream_from_memory(data []u8, looping bool) !&DataStream {
	encoded := data.clone(rm.allocator)
	d := new_decoder_from_memory(encoded, rm.decoder_config()) or {
		encoded.free()
		return err
	}
	return rm.new_stream_of(d, encoded, looping)
}

// new_stream_of returns a stream of decoder `d` that decodes `encoded`, or a file if `encoded` is empty.
fn (rm &ResourceManager) new_stream_of(d &Decoder, encoded []u8, looping bool) !&DataStream {
	alloc :: rm.allocator
	page :: d.output.sample_rate * rm.config.stream_page_ms / 1000
	s := &DataStream{
		manager:     rm
		decoder:     d
		ring:        new_ring_buffer(page * 2, d.output.channels, alloc) or {
			d.free()
			if encoded.len > 0 {
				alloc.free(encoded.data)
			}
			return err
		}
		encoded:     encoded
		scratch:     []f32{len: c_block_pcm_frames * d.output.channels, @allocator: alloc}
		channels:    d.output.channels
		sample_rate: d.output.sample_rate
		length:      d.length()
		is_looping:  looping
		seek_target: -1
		mutex:       async.make_mutex(alloc)
		@allocator:  alloc
	}

	// decode first page now so playback start is gapless
	s.fill()
	rm.mutex.lock()
	rm.streams << s
	rm.mutex.unlock()
	return s
}

// free_stream frees `s`.
pub fn (rm &ResourceManager) free_stream(s &DataStream) {
	rm.mutex.lock()
	for i, other in rm.streams {
		if other == s {
			rm.streams.delete(i)
			break
		}
	}
	rm.mutex.unlock()
	s.decoder.free()
	if s.encoded.len > 0 {
		s.encoded.free()
	}
	s.ring.free()
	s.scratch.free()
	s.mutex.destroy()
	rm.allocator.free(s)
}

// set_looping sets `s` to wrap seamlessly. aka. loop.
pub fn (s &DataStream) set_looping(looping bool) {
	s.is_looping = looping
}

// fill fills ring of `s` with decoded frames.
fn (s &DataStream) fill() bool {
	did_work := false
	if atomic.load_u32(&s.seek_pending) == u32(1) {
		s.mutex.lock()
		s.decoder.seek(s.seek_target) or {}
		s.ring.reset()
		s.read_cursor = s.seek_target
		atomic.store_u32(&s.end_reached, u32(0))
		atomic.store_u32(&s.seek_pending, u32(0))
		s.mutex.unlock()
		did_work = true
	}
	block :: s.scratch.len / s.channels
	for atomic.load_u32(&s.end_reached) == u32(0) && s.ring.available_write() >= block {
		got :: s.decoder.read_f32(s.scratch.data, block)
		s.ring.write(s.scratch.data, got)
		did_work = true
		if got < block {
			if s.is_looping && got + s.decoder.length() > 0 {
				s.decoder.seek(0) or { atomic.store_u32(&s.end_reached, u32(1)) }
			} else {
				atomic.store_u32(&s.end_reached, u32(1))
			}
		}
	}
	return did_work
}

// data_source returns `s` as a `DataSource`.
pub fn (s &DataStream) data_source() DataSource {
	return make_data_source(s, DataSourceVTable{
		read_:   fn(obj &void, dst &f32, pcm_frames int) int {
			s := &DataStream(obj)
			if atomic.load_u32(&s.seek_pending) == u32(1) || !s.mutex.try_lock() {
				return 0
			}
			got :: s.ring.read(dst, pcm_frames)
			s.mutex.unlock()
			s.read_cursor += i64(got)
			if s.is_looping && s.length > 0 && s.read_cursor >= s.length {
				s.read_cursor -= s.length
			}
			return got
		}
		seek_:   fn(obj &void, pcm_frame i64) bool {
			s := &DataStream(obj)
			s.seek_target = pcm_frame
			atomic.store_u32(&s.seek_pending, u32(1))
			if !s.manager.has_worker {
				s.fill()
			}
			return true
		}
		format_: fn(obj &void) DataFormat {
			s :: &DataStream(obj)
			return DataFormat{
				channels:    s.channels
				sample_rate: s.sample_rate
			}
		}
		cursor_: fn(obj &void) i64 {
			return (&DataStream(obj)).read_cursor
		}
		length_: fn(obj &void) i64 {
			return (&DataStream(obj)).length
		}
		busy_:   fn(obj &void) bool {
			s :: &DataStream(obj)
			is_seeking :: atomic.load_u32(&s.seek_pending) == u32(1)
			is_decoding :: atomic.load_u32(&s.end_reached) == u32(0)
			return is_seeking || is_decoding || s.ring.available_read() > 0
		}
	})
}
