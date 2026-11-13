// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

@[params]
pub struct AudioBufferConfig {
	channels    int = 2
	sample_rate int = c_default_sample_rate
	pcm_frames  i64 // frames of silence to allocate if `data` is empty
	data        []f32 // interleaved frames
	copy        bool // copy `data`
	allocator   mem.Allocator
}

pub struct AudioBuffer {
	channels    int
	sample_rate int
	pcm_frames  i64
	data        []f32
	owns_data   bool
	cursor      i64
	allocator   mem.Allocator
}

// new_audio_buffer returns a heap allocated buffer of `cfg`.
pub fn new_audio_buffer(cfg AudioBufferConfig) !&AudioBuffer {
	if cfg.channels < 1 || cfg.channels > c_max_channels || cfg.sample_rate < 1 {
		return error('audio: unsupported buffer format ${cfg.channels} channels at ${cfg.sample_rate} Hz'@error)
	}
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	b := &AudioBuffer{
		channels:    cfg.channels
		sample_rate: cfg.sample_rate
		allocator:   alloc
		@allocator:  alloc
	}
	if cfg.data.len > 0 {
		b.pcm_frames = i64(cfg.data.len / cfg.channels)
		if cfg.copy {
			b.data = []f32{len: cfg.data.len, @allocator: alloc}
			copy_f32(b.data.data, cfg.data.data, i64(cfg.data.len))
			b.owns_data = true
		} else {
			b.data = cfg.data
		}
	} else {
		b.pcm_frames = cfg.pcm_frames
		b.data = []f32{len: int(cfg.pcm_frames) * cfg.channels, @allocator: alloc}
		b.owns_data = true
	}
	return b
}

// free frees `b` and any owned frame data.
pub fn (b &AudioBuffer) free() {
	alloc :: b.allocator
	if b.owns_data {
		b.data.free()
	}
	alloc.free(b)
}

// pcm_frame_ptr returns address of PCM frame `pcm_frame`.
pub fn (b &AudioBuffer) pcm_frame_ptr(pcm_frame i64) &f32 {
	return &b.data[int(pcm_frame) * b.channels]
}

// read reads up to `pcm_frames` frames at the cursor into `dst` and returns frames read.
pub fn (b &AudioBuffer) read(dst &f32, pcm_frames int) int {
	left :: b.pcm_frames - b.cursor
	count :: if i64(pcm_frames) < left { pcm_frames } else { int(left) }
	if count <= 0 {
		return 0
	}
	copy_f32(dst, b.pcm_frame_ptr(b.cursor), i64(count * b.channels))
	b.cursor += i64(count)
	return count
}

// seek seeks to `pcm_frame`.
pub fn (b &AudioBuffer) seek(pcm_frame i64) ! {
	if pcm_frame < 0 || pcm_frame > b.pcm_frames {
		return error('audio: seek to frame ${pcm_frame} of ${b.pcm_frames}'@error)
	}
	b.cursor = pcm_frame
}

// data_source returns `b` as a `DataSource`.
// NOTE: `data_source` reads from cursor of `b`, which can be a problem if several sources wants to read from the same audio buffer.
// To avoid this use one `AudioBuffer` per sound instead. `AudioBuffer`s can share memory if constructed with e.g. `new_audio_buffer(data: b.data)`
pub fn (b &AudioBuffer) data_source() DataSource {
	return make_data_source(b, DataSourceVTable{
		read_:   fn(obj &void, dst &f32, pcm_frames int) int {
			return (&AudioBuffer(obj)).read(dst, pcm_frames)
		}
		seek_:   fn(obj &void, pcm_frame i64) bool {
			(&AudioBuffer(obj)).seek(pcm_frame) or { return false }
			return true
		}
		format_: fn(obj &void) DataFormat {
			b :: &AudioBuffer(obj)
			return DataFormat{
				channels:    b.channels
				sample_rate: b.sample_rate
			}
		}
		cursor_: fn(obj &void) i64 {
			return (&AudioBuffer(obj)).cursor
		}
		length_: fn(obj &void) i64 {
			return (&AudioBuffer(obj)).pcm_frames
		}
	})
}
