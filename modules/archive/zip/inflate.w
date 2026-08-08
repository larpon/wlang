// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import io

$import mem
$import hash.crc

pub c_window_size :: 32768

pub c_max_match :: 258

pub c_min_match :: 3

// c_fast_bits is the width of the direct Huffman lookup table (`1 << c_fast_bits` entries).
//
// 9 covers literal/length code produced by a balanced tree and keep the table at 512 `u16`s.
// (fits both in cache and stay below bytecode VM's value stack limit)
c_fast_bits :: 9

c_fast_size :: 1 << c_fast_bits

c_max_bits :: 15

// c_max_symbols is the largest alphabet in the format (literal/length has 288 codes).
c_max_symbols :: 288

c_num_lit_codes :: 288

c_num_dist_codes :: 32

c_num_clen_codes :: 19

pub c_clen_order :: [19]u8{16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15}

// TODO: W should format this nicer if user wished for it...
pub c_length_base :: [29]u16{
	3,
	4,
	5,
	6,
	7,
	8,
	9,
	10,
	11,
	13,
	15,
	17,
	19,
	23,
	27,
	31,
	35,
	43,
	51,
	59,
	67,
	83,
	99,
	115,
	131,
	163,
	195,
	227,
	258,
}

// c_length_extra is the number of extra bits for literal/length codes 257..285.
pub c_length_extra :: [29]u8{0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0}

// c_dist_base is the base match distance for distance codes 0..29.
pub c_dist_base :: [30]u32{
	1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129,
	193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
}

// c_dist_extra is the number of extra bits for distance codes 0..29.
pub c_dist_extra :: [30]u8{
	0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6,
	6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
}

// Huff represents a *decoded* Huffman tree
struct Huff {
	count  [16]u16
	symbol [c_max_symbols]u16
	fast   [c_fast_size]u16
	maxlen int
}

// c_fast_sym_mask extracts the symbol from a `Huff.fast` entry
c_fast_sym_mask :: u16((1 << c_fast_bits) - 1)

// reverse_bits returns the low `n` bits of `v`, reversed.
fn reverse_bits(v int, n int) int {
	r := 0
	x := v
	for _ in 0..n {
		r = (r << 1) | (x & 1)
		x = x >> 1
	}
	return r
}

fn (h &Huff) build(lengths &u8, n int) ! {
	for i in 0..16 {
		h.count[i] = u16(0)
	}
	for s in 0..n {
		h.count[int(lengths[s])] = h.count[int(lengths[s])] + u16(1)
	}
	if int(h.count[0]) == n {
		// No codes at all. Legal for a distance tree in a literals-only stream.
		h.maxlen = 0
		for i in 0..c_fast_size {
			h.fast[i] = u16(0)
		}
		return
	}

	// Reject over-subscribed trees, and remember whether the tree is complete.
	left := 1
	for l in 1..16 {
		left = left << 1
		left = left - int(h.count[l])
		if left < 0 {
			return error('zip: over-subscribed Huffman tree in the compressed data', code: c_err_bad_format)
		}
	}

	// Canonical ordering: `offs[l]` is where the first symbol of length `l` goes in `symbol`.
	offs := [16]u16{}
	offs[1] = u16(0)
	for l in 1..15 {
		offs[l + 1] = offs[l] + h.count[l]
	}
	maxlen := 0
	for s in 0..n {
		l :: int(lengths[s])
		if l != 0 {
			h.symbol[int(offs[l])] = u16(s)
			offs[l] = offs[l] + u16(1)
			if l > maxlen {
				maxlen = l
			}
		}
	}
	h.maxlen = maxlen

	// A single-code tree is only valid for distances; `left == 1` then. Anything else incomplete
	// is corrupt.
	total := n - int(h.count[0])
	if left > 0 && total != 1 {
		return error('zip: incomplete Huffman tree in the compressed data', code: c_err_bad_format)
	}

	for i in 0..c_fast_size {
		h.fast[i] = u16(0)
	}
	code := 0
	idx := 0
	for l in 1..16 {
		cnt :: int(h.count[l])
		for _ in 0..cnt {
			sym :: h.symbol[idx]
			idx++
			if l <= c_fast_bits {
				rev :: reverse_bits(code, l)
				step :: 1 << l
				packed :: u16((l << c_fast_bits)) | sym
				j := rev
				for j < c_fast_size {
					h.fast[j] = packed
					j = j + step
				}
			}
			code++
		}
		code = code << 1
	}
	return
}

pub struct Inflater {
	src       &io.Reader
	src_at    u64 // next byte to read from `src`
	src_end   u64 // never read at, or past, this

	inbuf     &u8
	incap     int
	inlen     int // (valid) bytes in `inbuf`
	inpos     int // next byte of `inbuf`

	bitbuf    u64
	bitcnt    int

	out       &u8
	outcap    int
	wpos      int // bytes currently in `out`
	flushed   int // bytes of `out`, already handed to the writer

	dst       &io.Writer

	lit       &Huff
	dist      &Huff

	crc       u32
	total_in  u64 // compressed bytes processed
	total_out u64 // uncompressed bytes produced
	expected  u64 // uncompressed total, if known, for progress reporting
	done      bool

	opts      Options
	entry     string
	index     int
	count     int
	allocator mem.Allocator
}

// new_inflater builds a decompressor reading from `src` and writing to `dst`.
pub fn new_inflater(src &io.Reader, dst &io.Writer, opts Options) !&Inflater {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	chunk :: opts.chunk()
	outcap :: c_window_size + chunk + c_max_match
	inbuf := &u8(alloc.alloc(u64(chunk)))
	out := &u8(alloc.alloc(u64(outcap)))
	if inbuf == nil || out == nil {
		if inbuf != nil {
			alloc.free(inbuf)
		}
		if out != nil {
			alloc.free(out)
		}
		return error('zip: cannot allocate the decompression buffers', code: c_err_io)
	}
	lit := &Huff{
		@allocator: alloc
	}
	dist := &Huff{
		@allocator: alloc
	}
	return &Inflater{
		src:        src
		src_at:     u64(0)
		src_end:    u64(0)
		inbuf:      inbuf
		incap:      chunk
		inlen:      0
		inpos:      0
		bitbuf:     u64(0)
		bitcnt:     0
		out:        out
		outcap:     outcap
		wpos:       0
		flushed:    0
		dst:        dst
		lit:        lit
		dist:       dist
		crc:        crc.crc32_begin()
		total_in:   u64(0)
		total_out:  u64(0)
		expected:   u64(0)
		done:       false
		opts:       opts
		entry:      ''
		index:      -1
		count:      0
		allocator:  alloc
		@allocator: alloc
	}
}

// reset points the decompressor at a new stream, spanning `[at, at + len)`.
pub fn (z &Inflater) reset(at u64, len u64) {
	z.src_at = at
	z.src_end = at + len
	z.inlen = 0
	z.inpos = 0
	z.bitbuf = u64(0)
	z.bitcnt = 0
	z.wpos = 0
	z.flushed = 0
	z.crc = crc.crc32_begin()
	z.total_in = u64(0)
	z.total_out = u64(0)
	z.done = false
}

// label labels the stream for progress reports.
pub fn (z &Inflater) label(name string, index int, count int) {
	z.entry = name
	z.index = index
	z.count = count
}

// expect records the uncompressed size, if it is known.
pub fn (z &Inflater) expect(total u64) {
	z.expected = total
}

// retarget points the decompressor at a different writer.
pub fn (z &Inflater) retarget(dst &io.Writer) {
	z.dst = dst
}

// crc32 returns the CRC-32 of everything decompressed since the last `reset`.
pub fn (z &Inflater) crc32() u32 {
	return crc.crc32_end(z.crc)
}

// bytes_in returns how many compressed bytes were processed since the last `reset`.
pub fn (z &Inflater) bytes_in() u64 {
	return z.total_in
}

// bytes_out returns how many uncompressed bytes were produced since the last `reset`.
pub fn (z &Inflater) bytes_out() u64 {
	return z.total_out
}

// free releases the decompressor's buffers and `z` itself.
pub fn (z &Inflater) free() {
	if z.inbuf != nil {
		z.allocator.free(z.inbuf)
		z.inbuf = nil
	}
	if z.out != nil {
		z.allocator.free(z.out)
		z.out = nil
	}
	if z.lit != nil {
		z.allocator.free(z.lit)
		z.lit = nil
	}
	if z.dist != nil {
		z.allocator.free(z.dist)
		z.dist = nil
	}
	z.allocator.free(z)
}

// fill reads in next chunk of compressed input.
// fill returns `false` if at the end of the stream.
fn (z &Inflater) fill() !bool {
	if z.src_at >= z.src_end {
		z.inlen = 0
		z.inpos = 0
		return false
	}
	left :: z.src_end - z.src_at
	n := z.incap
	if u64(n) > left {
		n = int(left)
	}
	z.src.read_at(z.src_at, z.inbuf, n)!
	z.src_at = z.src_at + u64(n)
	z.inlen = n
	z.inpos = 0
	return true
}

fn (z &Inflater) refill() ! {
	for z.bitcnt <= 56 {
		if z.inpos >= z.inlen {
			more :: z.fill()!
			if !more {
				return
			}
		}
		z.bitbuf = z.bitbuf | (u64(z.inbuf[z.inpos]) << u64(z.bitcnt))
		z.inpos++
		z.bitcnt = z.bitcnt + 8
		z.total_in = z.total_in + u64(1)
	}
	return
}

fn (z &Inflater) need(n int) ! {
	if z.bitcnt >= n {
		return
	}
	z.refill()!
	if z.bitcnt < n {
		return error('zip: compressed data ended in the middle of a code', code: c_err_bad_format)
	}
	return
}

// bits returns the next `n` bits (`n` up to 32), least significant bit first.
fn (z &Inflater) bits(n int) !int {
	if n == 0 {
		return 0
	}
	z.need(n)!
	v :: int(z.bitbuf & ((u64(1) << u64(n)) - u64(1)))
	z.bitbuf = z.bitbuf >> u64(n)
	z.bitcnt = z.bitcnt - n
	return v
}

// decode reads one Huffman symbol from the stream.
fn (z &Inflater) decode(h &Huff) !int {
	if z.bitcnt < c_max_bits {
		z.refill()!
	}
	if z.bitcnt >= c_fast_bits {
		e :: h.fast[int(z.bitbuf & u64(c_fast_size - 1))]
		if e != u16(0) {
			l :: int(e >> c_fast_bits)
			z.bitbuf = z.bitbuf >> u64(l)
			z.bitcnt = z.bitcnt - l
			return int(e & c_fast_sym_mask)
		}
	}

	code := 0
	first := 0
	index := 0
	for l in 1..16 {
		z.need(1)!
		code = code | int(z.bitbuf & u64(1))
		z.bitbuf = z.bitbuf >> u64(1)
		z.bitcnt = z.bitcnt - 1
		cnt :: int(h.count[l])
		if code - first < cnt {
			return int(h.symbol[index + (code - first)])
		}
		index = index + cnt
		first = (first + cnt) << 1
		code = code << 1
	}
	return error('zip: invalid Huffman code in the compressed data', code: c_err_bad_format)
}

// flush flushes everything since last `flush()`, then forward the "window".
fn (z &Inflater) flush(slide bool) ! {
	n :: z.wpos - z.flushed
	if n > 0 {
		z.crc = crc.crc32_update(z.crc, z.out + z.flushed, n)
		if z.dst != nil {
			z.dst.write(z.out + z.flushed, n)!
		}
		z.total_out = z.total_out + u64(n)
		z.flushed = z.wpos
	}
	if slide && z.wpos > c_window_size {
		keep :: c_window_size
		mem.memcpy(z.out, z.out + (z.wpos - keep), isize(keep))
		z.wpos = keep
		z.flushed = keep
	}
	if z.opts.on_progress != nil && n > 0 {
		ok :: z.opts.on_progress(Progress{
			op:          .extract
			entry_index: z.index
			entry_count: z.count
			entry_name:  z.entry
			entry_done:  z.total_out
			entry_total: z.expected
			total_done:  z.total_out
			total_total: z.expected
		}, z.opts.user_data)
		if !ok {
			return error('zip: cancelled while decompressing', code: c_err_cancelled)
		}
	}
	return
}

// room makes room for at least `n` bytes can be written to the output "window".
fn (z &Inflater) room(n int) ! {
	if z.wpos + n <= z.outcap {
		return
	}
	z.flush(true)!
	if z.wpos + n > z.outcap {
		return error('zip: decompression window overflow (${n} bytes needed)'@error, code: c_err_generic)
	}
	return
}

// stored copies an uncompressed block.
fn (z &Inflater) stored() ! {
	// Discard rest of current byte
	drop :: z.bitcnt & 7
	z.bitbuf = z.bitbuf >> u64(drop)
	z.bitcnt = z.bitcnt - drop

	len :: z.bits(16)!
	nlen :: z.bits(16)!
	if len != (nlen ^ 0xFFFF) {
		return error('zip: stored block length check failed (${len} vs ${nlen})'@error, code: c_err_bad_format)
	}
	left := len
	for left > 0 {
		z.room(1)!
		space := z.outcap - z.wpos
		if space > left {
			space = left
		}
		took := 0
		for took < space && z.bitcnt >= 8 {
			z.out[z.wpos + took] = u8(z.bitbuf & u64(0xFF))
			z.bitbuf = z.bitbuf >> u64(8)
			z.bitcnt = z.bitcnt - 8
			took++
		}
		for took < space {
			if z.inpos >= z.inlen {
				more :: z.fill()!
				if !more {
					return error('zip: stored block is truncated', code: c_err_bad_format)
				}
			}
			avail := z.inlen - z.inpos
			want := space - took
			if avail > want {
				avail = want
			}
			mem.memcpy(z.out + (z.wpos + took), z.inbuf + z.inpos, isize(avail))
			z.inpos = z.inpos + avail
			z.total_in = z.total_in + u64(avail)
			took = took + avail
		}
		z.wpos = z.wpos + took
		left = left - took
	}
	return
}

// fixed_lengths fills `lengths` with the fixed literal/length code lengths of RFC 1951 3.2.6.
fn fixed_lit_lengths(lengths &u8) {
	for i in 0..144 {
		lengths[i] = u8(8)
	}
	for i in 144..256 {
		lengths[i] = u8(9)
	}
	for i in 256..280 {
		lengths[i] = u8(7)
	}
	for i in 280..288 {
		lengths[i] = u8(8)
	}
}

// dynamic reads a dynamic block's header and build two Huffman trees.
fn (z &Inflater) dynamic(lengths &u8) ! {
	hlit :: z.bits(5)! + 257
	hdist :: z.bits(5)! + 1
	hclen :: z.bits(4)! + 4
	if hlit > c_num_lit_codes - 2 || hdist > c_num_dist_codes - 2 {
		return error('zip: dynamic block declares too many codes (${hlit} literal, ${hdist} distance)'@error, code: c_err_bad_format)
	}
	for i in 0..c_num_clen_codes {
		lengths[i] = u8(0)
	}
	for i in 0..hclen {
		lengths[int(c_clen_order[i])] = u8(z.bits(3)!)
	}
	z.lit.build(lengths, c_num_clen_codes)!

	// Now the literal/length and distance code lengths, run length encoded
	total :: hlit + hdist
	n := 0
	for n < total {
		sym :: z.decode(z.lit)!
		if sym < 16 {
			lengths[n] = u8(sym)
			n++
		} else if sym == 16 {
			if n == 0 {
				return error('zip: dynamic block repeats a code length before there is one', code: c_err_bad_format)
			}
			prev :: lengths[n - 1]
			rep :: 3 + z.bits(2)!
			if n + rep > total {
				return error('zip: dynamic block code length repeat runs past the end', code: c_err_bad_format)
			}
			for _ in 0..rep {
				lengths[n] = prev
				n++
			}
		} else if sym == 17 {
			rep :: 3 + z.bits(3)!
			if n + rep > total {
				return error('zip: dynamic block zero run runs past the end', code: c_err_bad_format)
			}
			for _ in 0..rep {
				lengths[n] = u8(0)
				n++
			}
		} else {
			rep :: 11 + z.bits(7)!
			if n + rep > total {
				return error('zip: dynamic block zero run runs past the end', code: c_err_bad_format)
			}
			for _ in 0..rep {
				lengths[n] = u8(0)
				n++
			}
		}
	}
	if lengths[256] == u8(0) {
		return error('zip: dynamic block has no end-of-block code', code: c_err_bad_format)
	}
	z.lit.build(lengths, hlit)!
	z.dist.build(lengths + hlit, hdist)!
	return
}

// block decodes one Huffman coded block (fixed or dynamic) until its end-of-block symbol.
fn (z &Inflater) block() ! {
	for {
		sym :: z.decode(z.lit)!
		if sym < 256 {
			z.room(1)!
			z.out[z.wpos] = u8(sym)
			z.wpos++
			continue
		}
		if sym == 256 {
			return
		}
		li :: sym - 257
		if li >= 29 {
			return error('zip: invalid length code ${sym} in the compressed data'@error, code: c_err_bad_format)
		}
		len := int(c_length_base[li]) + z.bits(int(c_length_extra[li]))!

		dsym :: z.decode(z.dist)!
		if dsym >= 30 {
			return error('zip: invalid distance code ${dsym} in the compressed data'@error, code: c_err_bad_format)
		}
		dist :: int(c_dist_base[dsym]) + z.bits(int(c_dist_extra[dsym]))!

		z.room(len)!
		if dist > z.wpos {
			return error('zip: match distance ${dist} reaches before the start of the data'@error, code: c_err_bad_format)
		}
		from :: z.wpos - dist
		if dist >= len {
			mem.memcpy(z.out + z.wpos, z.out + from, isize(len))
		} else {
			for k in 0..len {
				z.out[z.wpos + k] = z.out[from + k]
			}
		}
		z.wpos = z.wpos + len
	}
	return
}

// run decompresses the whole stream.
pub fn (z &Inflater) run() ! {
	lengths := &u8(z.allocator.alloc(u64(c_num_lit_codes + c_num_dist_codes)))
	if lengths == nil {
		return error('zip: cannot allocate the code length buffer', code: c_err_io)
	}
	defer {
		z.allocator.free(lengths)
	}
	for {
		final :: z.bits(1)!
		btype :: z.bits(2)!
		if btype == 0 {
			z.stored()!
		} else if btype == 1 {
			fixed_lit_lengths(lengths)
			z.lit.build(lengths, c_num_lit_codes)!
			for i in 0..c_num_dist_codes {
				lengths[i] = u8(5)
			}
			z.dist.build(lengths, c_num_dist_codes)!
			z.block()!
		} else if btype == 2 {
			z.dynamic(lengths)!
			z.block()!
		} else {
			return error('zip: reserved DEFLATE block type 3 in the compressed data', code: c_err_bad_format)
		}
		if final == 1 {
			break
		}
	}
	z.flush(false)!
	z.done = true
	return
}

// inflate_stream decompresses `len` bytes at `at` in `src` into `dst`.
// inflate_stream returns the number of uncompressed bytes produced.
pub fn inflate_stream(src &io.Reader, at u64, len u64, dst &io.Writer, opts Options) !u64 {
	z :: new_inflater(src, dst, opts)!
	defer {
		z.free()
	}
	z.reset(at, len)
	z.run()!
	return z.bytes_out()
}

// inflate_bytes decompresses the raw DEFLATE stream `b` and returns the result.
// NOTE: returned array is allocated via `opts.allocator` (the caller should free)
pub fn inflate_bytes(b []u8, opts Options) ![]u8 {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	src :: io.new_reader_from_bytes(b, alloc)!
	defer {
		src.free()
	}
	dst :: io.new_writer_to_memory(u64(b.len) * u64(4), alloc)!
	defer {
		dst.free()
	}
	inflate_stream(src, u64(0), u64(b.len), dst, opts)!
	return writer_take(dst, alloc)
}

// writer_take copies a memory writer's bytes into an array, allocated by `a`.
fn writer_take(s &io.Writer, a mem.Allocator) []u8 {
	n :: int(s.size())
	out := []u8{len: n, @allocator: a}
	if n > 0 {
		mem.memcpy(out.data, s.data(), isize(n))
	}
	return out
}
