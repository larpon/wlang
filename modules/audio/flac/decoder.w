// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import io
$import math.bits

c_read_buffer_len :: 65536 // input buffer size of a `Decoder`
c_buffer_history :: 8 // bytes kept before read position because the bit cache can give them back
c_header_peek :: 16 // max FLAC frame header size
c_scan_limit_blocks :: 8 // max blocks a seek decodes forward before it bisects

// Decoder decodes a FLAC stream from an `io.Reader`.
pub struct Decoder {
	reader               &io.Reader
	allocator            mem.Allocator
	stream_info          Info
	min_block_size       int
	max_block_size       int
	max_flac_frame_size  int
	total_pcm_frames     i64 // `0` if unknown
	first_flac_frame_pos i64
	stream_size          i64
	md5                  [16]u8
	seek_pcm_samples     &i64
	seek_offsets         &i64
	seek_len             int
	buf                  &u8
	buf_len              int
	buf_pos              int
	buf_file_pos         i64
	cache                u64
	cache_bits           int
	crc_pos              int
	crc                  u16
	samples              &i64 // `max_block_size` planar samples per channel
	block_start          i64
	block_len            int
	block_pos            int
	is_at_end            bool
}

// new_decoder reads the metadata of the FLAC stream in `r` and returns a heap allocated `Decoder`.
pub fn new_decoder(r &io.Reader, a mem.Allocator) !&Decoder {
	alloc :: __pick_allocator(a, context.@allocator)
	d := &Decoder{
		reader:           r
		allocator:        alloc
		buf:              &u8(alloc.alloc(u64(c_read_buffer_len)))
		buf_file_pos:     i64(r.tell())
		stream_size:      (if r.has_size() { i64(r.size()) } else { i64(-1) })
		seek_pcm_samples: nil
		seek_offsets:     nil
		samples:          nil
		@allocator:       alloc
	}
	d.read_metadata() or {
		d.free()
		return err
	}
	return d
}

// free frees `d` and all its memory.
pub fn (d &Decoder) free() {
	a :: d.allocator
	a.free(d.buf)
	if d.samples != nil {
		a.free(d.samples)
	}
	if d.seek_pcm_samples != nil {
		a.free(d.seek_pcm_samples)
		a.free(d.seek_offsets)
	}
	a.free(d)
}

// info returns stream properties.
pub fn (d &Decoder) info() Info {
	return d.stream_info
}

// cursor returns index of next PCM frame to read.
pub fn (d &Decoder) cursor() i64 {
	return d.block_start + i64(d.block_pos)
}

// read_s32 reads up to `pcm_frames` interleaved PCM frames to `dst` and returns number read, or `0` at end.
// Samples are left justified to 32 bits.
pub fn (d &Decoder) read_s32(dst &i32, pcm_frames int) int {
	channels :: d.stream_info.channels
	scale :: i64(1) << (32 - d.stream_info.bits)
	done := 0
	for done < pcm_frames {
		if d.block_pos >= d.block_len && !d.decode_next_block() {
			break
		}
		count :: if pcm_frames - done < d.block_len - d.block_pos { pcm_frames - done } else { d.block_len - d.block_pos }
		for ch in 0..channels {
			src :: &d.samples[ch * d.max_block_size + d.block_pos]
			out := &dst[done * channels + ch]
			for i in 0..count {
				out[i * channels] = i32(src[i] * scale)
			}
		}
		d.block_pos += count
		done += count
	}
	return done
}

// read_f32 reads up to `pcm_frames` interleaved PCM frames to `dst` and returns number read, or `0` at end.
// Samples are in -1.0..1.0.
pub fn (d &Decoder) read_f32(dst &f32, pcm_frames int) int {
	channels :: d.stream_info.channels
	scale :: f32(1.0 / f64(i64(1) << (d.stream_info.bits - 1)))
	done := 0
	for done < pcm_frames {
		if d.block_pos >= d.block_len && !d.decode_next_block() {
			break
		}
		count :: if pcm_frames - done < d.block_len - d.block_pos { pcm_frames - done } else { d.block_len - d.block_pos }
		for ch in 0..channels {
			src :: &d.samples[ch * d.max_block_size + d.block_pos]
			out := &dst[done * channels + ch]
			for i in 0..count {
				out[i * channels] = f32(src[i]) * scale
			}
		}
		d.block_pos += count
		done += count
	}
	return done
}

// seek seeks to PCM frame `pcm_frame`.
pub fn (d &Decoder) seek(pcm_frame i64) ! {
	if pcm_frame < 0 || (d.total_pcm_frames > 0 && pcm_frame > d.total_pcm_frames) {
		return error('flac: seek to PCM frame ${pcm_frame} is out of range'@error)
	}
	d.is_at_end = false
	if pcm_frame >= d.block_start && pcm_frame < d.block_start + i64(d.block_len) {
		d.block_pos = int(pcm_frame - d.block_start)
		return
	}
	if d.total_pcm_frames > 0 && pcm_frame == d.total_pcm_frames {
		d.block_start = pcm_frame
		d.block_len = 0
		d.block_pos = 0
		d.is_at_end = true
		return
	}
	start_pos := d.first_flac_frame_pos
	start_pcm_sample := i64(0)
	for i in 0..d.seek_len {
		sample :: d.seek_pcm_samples[i]
		if sample >= start_pcm_sample && sample <= pcm_frame {
			start_pcm_sample = sample
			start_pos = d.first_flac_frame_pos + d.seek_offsets[i]
		}
	}
	next_start :: d.block_start + i64(d.block_len)
	is_near_ahead :: d.block_len > 0 && pcm_frame >= next_start && next_start >= start_pcm_sample && pcm_frame - next_start < i64(c_scan_limit_blocks * d.max_block_size)
	if !is_near_ahead {
		if d.seek_len == 0 && d.stream_size > 0 {
			start_pos = d.bisect(pcm_frame)!
		}
		d.set_position(start_pos)!
		d.block_start = 0
		d.block_len = 0
		d.block_pos = 0
	}
	for {
		d.decode_flac_frame()!
		if pcm_frame < d.block_start + i64(d.block_len) {
			break
		}
	}
	if pcm_frame < d.block_start {
		return error('flac: seek to PCM frame ${pcm_frame} passed it'@error)
	}
	d.block_pos = int(pcm_frame - d.block_start)
}

// bisect bisects the stream to find a FLAC frame that starts at or before PCM frame `pcm_frame`.
fn (d &Decoder) bisect(pcm_frame i64) !i64 {
	lo := d.first_flac_frame_pos
	hi := d.stream_size
	limit := i64(d.max_flac_frame_size) * 2
	if limit < 8192 {
		limit = 8192
	}
	header := FLACFrameHeader{}
	for hi - lo > limit {
		mid :: lo + (hi - lo) / 2
		d.set_position(mid)!
		if !d.find_flac_frame(&header) {
			hi = mid
			continue
		}
		pos :: d.position()
		if pos >= hi {
			hi = mid
		} else if d.first_pcm_sample_of(&header) <= pcm_frame {
			lo = pos
		} else {
			hi = mid
		}
	}
	return lo
}

// decode_next_block decodes the next FLAC frame and returns `false` at end of stream or on error.
fn (d &Decoder) decode_next_block() bool {
	if d.is_at_end || (d.total_pcm_frames > 0 && d.block_start + i64(d.block_len) >= d.total_pcm_frames) {
		return false
	}
	d.decode_flac_frame() or {
		d.is_at_end = true
		return false
	}
	return d.block_len > 0
}

// first_pcm_sample_of returns index of first PCM frame in FLAC frame of `h`.
fn (d &Decoder) first_pcm_sample_of(h &FLACFrameHeader) i64 {
	if h.is_variable {
		return i64(h.coded_number)
	}
	size :: if d.min_block_size == d.max_block_size { d.min_block_size } else { h.block_size }
	return i64(h.coded_number) * i64(size)
}

fn (d &Decoder) position() i64 {
	return d.buf_file_pos + i64(d.buf_pos) - i64(d.cache_bits >> 3)
}

fn (d &Decoder) set_position(pos i64) ! {
	d.cache = 0
	d.cache_bits = 0
	if pos >= d.buf_file_pos && pos <= d.buf_file_pos + i64(d.buf_len) {
		d.buf_pos = int(pos - d.buf_file_pos)
		return
	}
	d.reader.seek(u64(pos))!
	d.buf_file_pos = pos
	d.buf_len = 0
	d.buf_pos = 0
	d.crc_pos = 0
}

// fill_buffer fills the buffer with more bytes and returns `false` if none were read.
fn (d &Decoder) fill_buffer() bool {
	keep_from := d.buf_pos - c_buffer_history
	if keep_from < 0 {
		keep_from = 0
	}
	if d.crc_pos < keep_from {
		d.crc = crc16_update(d.crc, d.buf + isize(d.crc_pos), keep_from - d.crc_pos)
		d.crc_pos = keep_from
	}
	if keep_from > 0 {
		mem.memmove(d.buf, d.buf + isize(keep_from), isize(d.buf_len - keep_from))
		d.buf_len -= keep_from
		d.buf_pos -= keep_from
		d.crc_pos -= keep_from
		d.buf_file_pos += i64(keep_from)
	}
	if d.buf_len == c_read_buffer_len {
		return false
	}
	got :: d.reader.read(d.buf + isize(d.buf_len), c_read_buffer_len - d.buf_len) or { -1 }
	if got <= 0 {
		return false
	}
	d.buf_len += got
	return true
}

// has_bytes reads more bytes if needed and returns `true` if the buffer has `count` bytes after read position.
fn (d &Decoder) has_bytes(count int) bool {
	for d.buf_len - d.buf_pos < count {
		if !d.fill_buffer() {
			return false
		}
	}
	return true
}

// flush_cache flushes all whole bytes of the bit cache back to the buffer. It clears the remaining bits.
fn (d &Decoder) flush_cache() {
	d.buf_pos -= d.cache_bits >> 3
	d.cache = 0
	d.cache_bits = 0
}

fn (d &Decoder) refill_cache() {
	for d.cache_bits <= 56 {
		if d.buf_pos >= d.buf_len && !d.fill_buffer() {
			return
		}
		d.cache |= u64(d.buf[d.buf_pos]) << u64(56 - d.cache_bits)
		d.buf_pos++
		d.cache_bits += 8
	}
}

// read_bits reads `n` bits and returns them as an unsigned value. `n` is at most 56.
@[inline]
fn (d &Decoder) read_bits(n int) !u64 {
	if n == 0 {
		return u64(0)
	}
	if d.cache_bits < n {
		d.refill_cache()
		if d.cache_bits < n {
			return error('flac: unexpected end of data')
		}
	}
	value :: d.cache >> u64(64 - n)
	d.cache <<= u64(n)
	d.cache_bits -= n
	return value
}

// read_signed reads `n` bits and returns them as a two's complement value. `n` is at most 56.
@[inline]
fn (d &Decoder) read_signed(n int) !i64 {
	if n == 0 {
		return i64(0)
	}
	value :: d.read_bits(n)!
	return i64(value << u64(64 - n)) >> (64 - n)
}

// read_unary reads zero bits up to a one bit and returns the count of zero bits.
@[inline]
fn (d &Decoder) read_unary() !u64 {
	count := u64(0)
	for {
		if d.cache != 0 {
			zeros :: bits.leading_zeros_64(d.cache)
			d.cache = (d.cache << u64(zeros)) << 1
			d.cache_bits -= zeros + 1
			return count + u64(zeros)
		}
		count += u64(d.cache_bits)
		d.cache_bits = 0
		d.refill_cache()
		if d.cache_bits == 0 {
			return error('flac: unexpected end of data')
		}
	}
	return count
}

fn (d &Decoder) read_bytes(dst &u8, n int) ! {
	for i in 0..n {
		dst[i] = u8(d.read_bits(8)!)
	}
}

fn (d &Decoder) skip_bytes(count i64) ! {
	d.flush_cache()
	left := count
	for left > 0 {
		if d.buf_pos >= d.buf_len && !d.fill_buffer() {
			return error('flac: unexpected end of data')
		}
		avail :: i64(d.buf_len - d.buf_pos)
		step :: if left < avail { left } else { avail }
		d.buf_pos += int(step)
		left -= step
	}
}

fn (d &Decoder) read_metadata() ! {
	d.has_bytes(10)
	tag_len :: id3_len(d.buf + isize(d.buf_pos), d.buf_len - d.buf_pos)
	if tag_len > 0 {
		d.skip_bytes(i64(tag_len))!
	}
	magic := [4]u8{}
	d.read_bytes(&magic[0], 4)!
	if !is_flac(&magic[0], 4) {
		return error('flac: not a FLAC stream')
	}
	has_stream_info := false
	is_last := false
	for !is_last {
		is_last = d.read_bits(1)! == 1
		kind :: int(d.read_bits(7)!)
		body_len :: int(d.read_bits(24)!)
		if kind == 0 {
			if body_len < c_streaminfo_len {
				return error('flac: STREAMINFO is too short')
			}
			d.read_stream_info()!
			d.skip_bytes(i64(body_len - c_streaminfo_len))!
			has_stream_info = true
		} else if kind == 3 && d.seek_pcm_samples == nil {
			d.read_seek_table(body_len)!
		} else {
			d.skip_bytes(i64(body_len))!
		}
	}
	if !has_stream_info {
		return error('flac: no STREAMINFO block')
	}
	d.flush_cache()
	d.first_flac_frame_pos = d.position()
	if d.total_pcm_frames > 0 && d.stream_size > d.first_flac_frame_pos {
		d.stream_info.bitrate = int((d.stream_size - d.first_flac_frame_pos) * 8 * i64(d.stream_info.sample_rate) / d.total_pcm_frames)
	}
}

fn (d &Decoder) read_stream_info() ! {
	d.min_block_size = int(d.read_bits(16)!)
	d.max_block_size = int(d.read_bits(16)!)
	d.read_bits(24)!
	d.max_flac_frame_size = int(d.read_bits(24)!)
	sample_rate :: int(d.read_bits(20)!)
	channels :: int(d.read_bits(3)!) + 1
	sample_bits :: int(d.read_bits(5)!) + 1
	d.total_pcm_frames = i64(d.read_bits(36)!)
	d.read_bytes(&d.md5[0], 16)!
	if d.max_block_size < 16 || d.min_block_size > d.max_block_size || sample_bits < 4 || sample_rate == 0 {
		return error('flac: invalid STREAMINFO')
	}
	if d.samples != nil {
		return error('flac: STREAMINFO is repeated')
	}
	d.stream_info = Info{
		channels:    channels
		sample_rate: sample_rate
		pcm_frames:  if d.total_pcm_frames > 0 { d.total_pcm_frames } else { -1 }
		bits:        sample_bits
	}
	d.samples = &i64(d.allocator.alloc(u64(channels * d.max_block_size) * 8))
}

fn (d &Decoder) read_seek_table(body_len int) ! {
	count :: body_len / 18
	d.seek_pcm_samples = &i64(d.allocator.alloc(u64(count + 1) * 8))
	d.seek_offsets = &i64(d.allocator.alloc(u64(count + 1) * 8))
	for _ in 0..count {
		sample :: d.read_bits(32)! << 32 | d.read_bits(32)!
		offset :: d.read_bits(32)! << 32 | d.read_bits(32)!
		d.read_bits(16)!
		// placeholder points have all sample bits set
		if sample != ~u64(0) && offset < u64(1) << 62 {
			d.seek_pcm_samples[d.seek_len] = i64(sample)
			d.seek_offsets[d.seek_len] = i64(offset)
			d.seek_len++
		}
	}
	d.skip_bytes(i64(body_len - count * 18))!
}

// is_compatible returns `true` if a FLAC frame of `h` fits stream properties.
fn (d &Decoder) is_compatible(h &FLACFrameHeader) bool {
	return h.channels == d.stream_info.channels && (h.bits == 0 || h.bits == d.stream_info.bits) && (h.sample_rate == 0 || h.sample_rate == d.stream_info.sample_rate) && h.block_size <= d.max_block_size
}

// find_flac_frame finds the next valid FLAC frame header, moves the read position to it and parses it into `h`.
fn (d &Decoder) find_flac_frame(h &FLACFrameHeader) bool {
	d.flush_cache()
	for {
		d.has_bytes(c_header_peek)
		avail :: d.buf_len - d.buf_pos
		if avail < 2 {
			return false // end
		}
		p :: d.buf + isize(d.buf_pos)
		if p[0] == 0xFF && p[1] & 0xFE == 0xF8 {
			n :: if avail < c_header_peek { avail } else { c_header_peek }
			if parse_flac_frame_header(p, n, h) && d.is_compatible(h) {
				return true
			}
		}
		d.buf_pos++
	}
	return false // end
}

// decode_flac_frame decodes the FLAC frame at the read position to the block buffer.
fn (d &Decoder) decode_flac_frame() ! {
	d.flush_cache()
	header := FLACFrameHeader{}
	if !d.find_flac_frame(&header) {
		return error('flac: end of stream')
	}
	d.crc_pos = d.buf_pos
	d.crc = u16(0)
	d.buf_pos += header.header_len
	channels :: header.channels
	sample_bits :: d.stream_info.bits
	size :: header.block_size
	for ch in 0..channels {
		is_side :: (header.channel_mode == 1 && ch == 1) || (header.channel_mode == 2 && ch == 0) || (header.channel_mode == 3 && ch == 1)
		subframe_bits :: if is_side { sample_bits + 1 } else { sample_bits }
		d.read_subframe(&d.samples[ch * d.max_block_size], size, subframe_bits)!
	}
	padding :: d.cache_bits & 7
	d.cache <<= u64(padding)
	d.cache_bits -= padding
	d.flush_cache()
	d.crc = crc16_update(d.crc, d.buf + isize(d.crc_pos), d.buf_pos - d.crc_pos)
	if !d.has_bytes(2) {
		return error('flac: unexpected end of data')
	}
	footer :: u16(d.buf[d.buf_pos]) << 8 | u16(d.buf[d.buf_pos + 1])
	d.buf_pos += 2
	if footer != d.crc {
		return error('flac: FLAC frame CRC mismatch')
	}
	if header.channel_mode != 0 {
		decorrelate(d.samples, &d.samples[d.max_block_size], size, header.channel_mode)
	}
	d.block_start = d.first_pcm_sample_of(&header)
	d.block_len = size
	d.block_pos = 0
	if d.total_pcm_frames > 0 && d.block_start + i64(size) > d.total_pcm_frames {
		d.block_len = if d.block_start < d.total_pcm_frames { int(d.total_pcm_frames - d.block_start) } else { 0 }
	}
}

// decorrelate decorrelates the two coded channels at `first` and `second` into left and right channels.
fn decorrelate(first &i64, second &i64, n int, mode int) {
	if mode == 1 {
		// left, side
		for i in 0..n {
			second[i] = first[i] - second[i]
		}
	} else if mode == 2 {
		// side, right
		for i in 0..n {
			first[i] += second[i]
		}
	} else {
		// mid, side
		for i in 0..n {
			side :: second[i]
			mid :: (first[i] << 1) | (side & 1)
			first[i] = (mid + side) >> 1
			second[i] = (mid - side) >> 1
		}
	}
}

fn (d &Decoder) read_subframe(out &i64, n int, sample_bits int) ! {
	if d.read_bits(1)! != 0 {
		return error('flac: invalid subframe header')
	}
	kind :: int(d.read_bits(6)!)
	wasted := 0
	if d.read_bits(1)! == 1 {
		wasted = int(d.read_unary()!) + 1
	}
	value_bits :: sample_bits - wasted
	if value_bits < 1 {
		return error('flac: invalid wasted bits')
	}
	if kind == 0 {
		value :: d.read_signed(value_bits)!
		for i in 0..n {
			out[i] = value
		}
	} else if kind == 1 {
		for i in 0..n {
			out[i] = d.read_signed(value_bits)!
		}
	} else if kind >= 8 && kind <= 12 {
		order :: kind - 8
		if order > n {
			return error('flac: predictor order exceeds the block size')
		}
		for i in 0..order {
			out[i] = d.read_signed(value_bits)!
		}
		d.read_residual(out, n, order)!
		predict_fixed(out, n, order)
	} else if kind >= 32 {
		order :: kind - 31
		if order > n {
			return error('flac: predictor order exceeds the block size')
		}
		for i in 0..order {
			out[i] = d.read_signed(value_bits)!
		}
		precision :: int(d.read_bits(4)!) + 1
		if precision == 16 {
			return error('flac: invalid LPC precision')
		}
		shift :: int(d.read_signed(5)!)
		if shift < 0 {
			return error('flac: negative LPC shift')
		}
		coefs := [c_max_lpc_order]i64{}
		for i in 0..order {
			coefs[i] = d.read_signed(precision)!
		}
		d.read_residual(out, n, order)!
		predict_lpc(out, n, &coefs[0], order, shift)
	} else {
		return error('flac: reserved subframe type ${kind}'@error)
	}
	if wasted > 0 {
		for i in 0..n {
			out[i] <<= wasted
		}
	}
}

// read_residual reads and decodes the residual of samples `order`..`n` to `out`.
fn (d &Decoder) read_residual(out &i64, n int, order int) ! {
	method :: int(d.read_bits(2)!)
	if method > 1 {
		return error('flac: reserved residual coding method')
	}
	param_bits :: if method == 0 { 4 } else { 5 }
	escape :: (1 << param_bits) - 1
	partition_order :: int(d.read_bits(4)!)
	partition_len :: n >> partition_order
	if partition_len << partition_order != n || partition_len < order {
		return error('flac: invalid residual partition order')
	}
	pos := order
	for p in 0..1 << partition_order {
		end :: (p + 1) * partition_len
		k :: int(d.read_bits(param_bits)!)
		if k == escape {
			raw_bits :: int(d.read_bits(5)!)
			for pos < end {
				out[pos] = d.read_signed(raw_bits)!
				pos++
			}
			continue
		}
		for pos < end {
			unsigned_value :: (d.read_unary()! << u64(k)) | d.read_bits(k)!
			out[pos] = i64(unsigned_value >> 1) ^ -i64(unsigned_value & 1)
			pos++
		}
	}
}

// predict_fixed adds the fixed predictor of `order` to the residual in samples `order`..`n` of `out`.
fn predict_fixed(out &i64, n int, order int) {
	match order {
		1 {
			for i in 1..n {
				out[i] += out[i - 1]
			}
		}
		2 {
			for i in 2..n {
				out[i] += 2 * out[i - 1] - out[i - 2]
			}
		}
		3 {
			for i in 3..n {
				out[i] += 3 * out[i - 1] - 3 * out[i - 2] + out[i - 3]
			}
		}
		4 {
			for i in 4..n {
				out[i] += 4 * out[i - 1] - 6 * out[i - 2] + 4 * out[i - 3] - out[i - 4]
			}
		}
		else {}
	}
}

// predict_lpc adds the LPC predictor of `order` to the residual in samples `order`..`n` of `out`.
fn predict_lpc(out &i64, n int, coefs &i64, order int, shift int) {
	for i in order..n {
		sum := i64(0)
		for j in 0..order {
			sum += coefs[j] * out[i - 1 - j]
		}
		out[i] += sum >> shift
	}
}
