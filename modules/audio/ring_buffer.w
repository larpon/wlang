// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import async.atomic

// RingBuffer is a lock free queue of interleaved `f32` frames.
// One thread may `write` while another thread `read`s.
pub struct RingBuffer {
	channels  int
	capacity  int // frames
	data      []f32
	write_pos u64 // frames written since creation
	read_pos  u64 // frames read since creation
	allocator mem.Allocator
}

// new_ring_buffer returns a heap allocated `RingBuffer` of `capacity` frames of `channels`.
pub fn new_ring_buffer(capacity int, channels int, a mem.Allocator) !&RingBuffer {
	if capacity < 1 || channels < 1 || channels > c_max_channels {
		return error('audio: unsupported ring buffer of ${capacity} frames, ${channels} channels'@error)
	}
	alloc :: __pick_allocator(a, context.@allocator)
	return &RingBuffer{
		channels:   channels
		capacity:   capacity
		data:       []f32{len: capacity * channels, @allocator: alloc}
		allocator:  alloc
		@allocator: alloc
	}
}

// free frees `rb`.
pub fn (rb &RingBuffer) free() {
	alloc :: rb.allocator
	rb.data.free()
	alloc.free(rb)
}

// available_read returns amount of frames that can be read.
pub fn (rb &RingBuffer) available_read() int {
	return int(atomic.load_u64(&rb.write_pos) - atomic.load_u64(&rb.read_pos))
}

// available_write returns frames that can be written.
pub fn (rb &RingBuffer) available_write() int {
	return rb.capacity - rb.available_read()
}

// write writes up to `pcm_frames` frames of `src` and returns frames written.
pub fn (rb &RingBuffer) write(src &f32, pcm_frames int) int {
	count :: if pcm_frames < rb.available_write() { pcm_frames } else { rb.available_write() }
	pos :: atomic.load_u64(&rb.write_pos)
	start :: int(pos % u64(rb.capacity))
	first :: if count < rb.capacity - start { count } else { rb.capacity - start }
	copy_f32(&rb.data[start * rb.channels], src, i64(first * rb.channels))
	if count > first {
		copy_f32(rb.data.data, &src[first * rb.channels], i64((count - first) * rb.channels))
	}
	atomic.store_u64(&rb.write_pos, pos + u64(count))
	return count
}

// read reads up to `pcm_frames` frames into `dst` and returns frames read.
pub fn (rb &RingBuffer) read(dst &f32, pcm_frames int) int {
	count :: if pcm_frames < rb.available_read() { pcm_frames } else { rb.available_read() }
	pos :: atomic.load_u64(&rb.read_pos)
	start :: int(pos % u64(rb.capacity))
	first :: if count < rb.capacity - start { count } else { rb.capacity - start }
	copy_f32(dst, &rb.data[start * rb.channels], i64(first * rb.channels))
	if count > first {
		copy_f32(&dst[first * rb.channels], rb.data.data, i64((count - first) * rb.channels))
	}
	atomic.store_u64(&rb.read_pos, pos + u64(count))
	return count
}

// skip skips up to `pcm_frames` readable frames and returns frames skipped.
pub fn (rb &RingBuffer) skip(pcm_frames int) int {
	count :: if pcm_frames < rb.available_read() { pcm_frames } else { rb.available_read() }
	atomic.store_u64(&rb.read_pos, atomic.load_u64(&rb.read_pos) + u64(count))
	return count
}

// reset resets `rb` to empty.
// NOTE: other threads must not use `rb` during reset
pub fn (rb &RingBuffer) reset() {
	atomic.store_u64(&rb.read_pos, u64(0))
	atomic.store_u64(&rb.write_pos, u64(0))
}
