// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import io

$import mem
$import hash.crc

// c_window sliding "window" dictionary, always 64 KiB
c_window :: 65536

c_max_match :: 258

// c_num_literals literal/length alphabet: 256 literals plus 512 match codes
c_num_literals :: 768

// c_literal_bits width of the direct part of the literal table
c_literal_bits :: 12

// c_literal_table_size direct part plus room
c_literal_table_size :: 5120

// c_num_lengths alphabet the literal code *lengths* are themselves coded with
c_num_lengths :: 20

c_length_bits :: 6

c_length_table_size :: 96

// c_num_offsets offset alphabet of a method 3 block
c_num_offsets :: 8

c_offset_bits :: 7

c_offset_table_size :: 128

// c_method_offsets block method that carries an offset code of its own
c_method_offsets :: 3

// c_method_same_tables block method without a table (keep previous)
c_method_same_tables :: 1

// c_extra_bits how many extra bits each of the 32 length or offset slots
c_extra_bits :: [32]u8{
	0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
	7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13, 14, 14,
}

// c_slot_base value each of the 32 slots starts at
c_slot_base :: [32]u32{
	0, 1, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64, 96, 128, 192,
	256, 384, 512, 768, 1024, 1536, 2048, 3072, 4096, 6144, 8192, 12288, 16384, 24576, 32768, 49152,
}

// c_low_mask mask of the low `n` bits, for `n` up to 15
c_low_mask :: [16]u32{0, 1, 3, 7, 15, 31, 63, 127, 255, 511, 1023, 2047, 4095, 8191, 16383, 32767}

// c_delta code length is step, `(previous + 17 - symbol) mod 17`
c_delta :: [34]u8{
	0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16,
	0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16,
}

pub struct Decoder {
	src           &io.Reader
	src_at        u64 // next byte to read from `src`
	src_end       u64 // never read at, or past, this

	inbuf         &u8
	incap         int
	inlen         int // (valid) bytes in `inbuf`
	inpos         int // next byte of `inbuf`

	control       u32 // bits are taken from the bottom of this
	shift         int

	offset_len    &u8
	offset_table  &u16
	length_len    &u8
	length_table  &u16
	literal_len   &u8
	literal_table &u16

	method        int
	block_left    int // bytes of the current block left
	last_offset   int

	out           &u8 // `c_window` bytes of history
	outcap        int
	chunk         int
	wpos          int // bytes in `out`
	rpos          int
	avail         int

	total_in      u64
	allocator     mem.Allocator
}

// new_decoder returns a `Decoder` (decompressor) reading from `src`.
pub fn new_decoder(src &io.Reader, opts Options) !&Decoder {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	chunk :: opts.chunk()
	outcap :: c_window + chunk + 2 * c_max_match
	inbuf := &u8(alloc.alloc(u64(chunk)))
	out := &u8(alloc.alloc(u64(outcap)))
	offset_len := &u8(alloc.alloc(u64(c_num_offsets)))
	offset_table := &u16(alloc.alloc(u64(c_offset_table_size) * u64(2)))
	length_len := &u8(alloc.alloc(u64(c_num_lengths)))
	length_table := &u16(alloc.alloc(u64(c_length_table_size) * u64(2)))
	literal_len := &u8(alloc.alloc(u64(c_num_literals)))
	literal_table := &u16(alloc.alloc(u64(c_literal_table_size) * u64(2)))
	d := &Decoder{
		src:           src
		src_at:        u64(0)
		src_end:       u64(0)
		inbuf:         inbuf
		incap:         chunk
		inlen:         0
		inpos:         0
		control:       u32(0)
		shift:         -16
		offset_len:    offset_len
		offset_table:  offset_table
		length_len:    length_len
		length_table:  length_table
		literal_len:   literal_len
		literal_table: literal_table
		method:        0
		block_left:    0
		last_offset:   1
		out:           out
		outcap:        outcap
		chunk:         chunk
		wpos:          0
		rpos:          0
		avail:         0
		total_in:      u64(0)
		allocator:     alloc
		@allocator:    alloc
	}
	if inbuf == nil || out == nil || offset_len == nil || offset_table == nil || length_len == nil || length_table == nil
		|| literal_len == nil || literal_table == nil {
		d.free()
		return error('lzx: cannot allocate the decompression buffers', code: c_err_io)
	}
	return d
}

// free free up all resources used by `d` including `d` itself.
pub fn (d &Decoder) free() {
	a :: d.allocator
	if d.inbuf != nil {
		a.free(d.inbuf)
		d.inbuf = nil
	}
	if d.out != nil {
		a.free(d.out)
		d.out = nil
	}
	if d.offset_len != nil {
		a.free(d.offset_len)
		d.offset_len = nil
	}
	if d.offset_table != nil {
		a.free(d.offset_table)
		d.offset_table = nil
	}
	if d.length_len != nil {
		a.free(d.length_len)
		d.length_len = nil
	}
	if d.length_table != nil {
		a.free(d.length_table)
		d.length_table = nil
	}
	if d.literal_len != nil {
		a.free(d.literal_len)
		d.literal_len = nil
	}
	if d.literal_table != nil {
		a.free(d.literal_table)
		d.literal_table = nil
	}
	a.free(d)
}

// reset resets the decompressor at stream spanning `[at, at + packed)`.
pub fn (d &Decoder) reset(at u64, packed u64) {
	d.src_at = at
	d.src_end = at + packed
	d.inlen = 0
	d.inpos = 0
	d.control = u32(0)
	d.shift = -16
	d.method = 0
	d.block_left = 0
	d.last_offset = 1
	d.total_in = u64(0)
	for i in 0..c_num_offsets {
		d.offset_len[i] = u8(0)
	}
	for i in 0..c_num_literals {
		d.literal_len[i] = u8(0)
	}

	mem.memset(d.out, 0, isize(c_window))
	d.wpos = c_window
	d.rpos = c_window
	d.avail = 0
}

// fill reads in the next chunk of compressed input.
// fill returns `false` if at the end of the stream.
fn (d &Decoder) fill() !bool {
	if d.src_at >= d.src_end {
		d.inlen = 0
		d.inpos = 0
		return false
	}
	left :: d.src_end - d.src_at
	n := d.incap
	if u64(n) > left {
		n = int(left)
	}
	d.src.read_at(d.src_at, d.inbuf, n)!
	d.src_at = d.src_at + u64(n)
	d.inlen = n
	d.inpos = 0
	return true
}

// next_byte returns the next raw byte of stream, `0` if nothing left.
fn (d &Decoder) next_byte() !int {
	if d.inpos >= d.inlen {
		more :: d.fill()!
		if !more {
			return 0
		}
	}
	b :: int(d.inbuf[d.inpos])
	d.inpos++
	d.total_in = d.total_in + u64(1)
	return b
}

fn (d &Decoder) refill() ! {
	d.shift = d.shift + 16
	hi :: d.next_byte()!
	lo :: d.next_byte()!
	d.control = d.control + (u32(hi) << u32(8 + d.shift)) + (u32(lo) << u32(d.shift))
	return
}

// drop drops `n` bits.
fn (d &Decoder) drop(n int) ! {
	d.control = d.control >> u32(n)
	d.shift = d.shift - n
	if d.shift < 0 {
		d.refill()!
	}
	return
}

// drop_one drops one bit
fn (d &Decoder) drop_one() ! {
	if d.shift == 0 {
		d.shift = 15
		hi :: d.next_byte()!
		lo :: d.next_byte()!
		d.control = d.control + (u32(hi) << u32(24)) + (u32(lo) << u32(16))
	} else {
		d.shift = d.shift - 1
	}
	d.control = d.control >> u32(1)
	return
}

// peek returns the next `n` bits
@[inline]
fn (d &Decoder) peek(n int) int {
	return int(d.control & c_low_mask[n])
}

// bits returns the next `n` bits (`n` up to 16) with least significant bit first.
@[inline]
fn (d &Decoder) bits(n int) !int {
	v :: d.peek(n)
	d.drop(n)!
	return v
}

// make_table builds a decoding table from `n` code lengths.
fn make_table(n int, bits int, lengths &u8, table &u16, table_size int) ! {
	mask := 1 << bits
	table_mask :: mask
	bit_mask := mask >> 1
	bit_num := 1
	pos := 0

	for bit_num <= bits {
		for sym in 0..n {
			if int(lengths[sym]) != bit_num {
				continue
			}
			// The table is indexed by the code read least significant bit first
			reverse := pos
			leaf := 0
			for _ in 0..bits {
				leaf = (leaf << 1) + (reverse & 1)
				reverse = reverse >> 1
			}
			pos = pos + bit_mask
			if pos > table_mask {
				return error('lzx: a Huffman table of ${n} symbols overruns its ${table_mask} entries'@error, code: c_err_bad_format)
			}
			step :: 1 << bit_num
			j := leaf
			for j < table_mask {
				table[j] = u16(sym)
				j = j + step
			}
		}
		bit_mask = bit_mask >> 1
		bit_num++
	}

	if pos != table_mask {
		// Codes longer than the table
		for sym in pos..table_mask {
			reverse := sym
			leaf := 0
			for _ in 0..bits {
				leaf = (leaf << 1) + (reverse & 1)
				reverse = reverse >> 1
			}
			table[leaf] = u16(0)
		}
		next_symbol := table_mask >> 1
		wide_pos := pos << 16
		wide_mask := table_mask << 16
		bit_mask = 32768

		for bit_num <= 16 {
			for sym in 0..n {
				if int(lengths[sym]) != bit_num {
					continue
				}
				reverse := wide_pos >> 16
				leaf := 0
				for _ in 0..bits {
					leaf = (leaf << 1) + (reverse & 1)
					reverse = reverse >> 1
				}
				for k in 0..bit_num - bits {
					if table[leaf] == u16(0) {
						if (next_symbol << 1) + 1 >= table_size {
							return error('lzx: Huffman table of ${n} symbols needs more than it has'@error, code: c_err_bad_format)
						}
						table[next_symbol << 1] = u16(0)
						table[(next_symbol << 1) + 1] = u16(0)
						table[leaf] = u16(next_symbol)
						next_symbol++
					}
					leaf = int(table[leaf]) << 1
					leaf = leaf + ((wide_pos >> (15 - k)) & 1)
				}
				table[leaf] = u16(sym)
				wide_pos = wide_pos + bit_mask
				if wide_pos > wide_mask {
					return error('lzx: Huffman table of ${n} symbols overruns its tree'@error, code: c_err_bad_format)
				}
			}
			bit_mask = bit_mask >> 1
			bit_num++
		}
		pos = wide_pos >> 16
	}
	if pos != table_mask {
		return error('lzx: incomplete Huffman table of ${n} symbols'@error, code: c_err_bad_format)
	}
	return
}

// read_length_symbol reads one symbol of the code that codes the literal lengths.
fn (d &Decoder) read_length_symbol() !int {
	sym := int(d.length_table[d.peek(c_length_bits)])
	if sym >= c_num_lengths {
		// Longer than the direct part
		steps := 0
		for sym >= c_num_lengths {
			sym = int(d.length_table[((int(d.control) >> c_length_bits) & 1) + (sym << 1)])
			d.drop_one()!
			steps++
			if steps > 16 {
				return error('lzx: code length went past the end of its table', code: c_err_bad_format)
			}
		}
		d.drop(c_length_bits)!
		return sym
	}
	d.drop(int(d.length_len[sym]))!
	return sym
}

// read_block_header reads method, code tables and length of next block.
fn (d &Decoder) read_block_header() ! {
	if d.shift < 0 {
		d.refill()!
	}
	d.method = d.peek(3)
	d.drop(3)!

	if d.method == c_method_offsets {
		for i in 0..c_num_offsets {
			d.offset_len[i] = u8(d.peek(3))
			d.drop(3)!
		}
		make_table(c_num_offsets, c_offset_bits, d.offset_len, d.offset_table, c_offset_table_size)!
	}

	hi :: d.bits(8)!
	mid :: d.bits(8)!
	lo :: d.bits(8)!
	d.block_left = (hi << 16) + (mid << 8) + lo

	if d.method == c_method_same_tables {
		return
	}

	pos := 0
	fix := 1
	max_symbol := 256
	for {
		for i in 0..c_num_lengths {
			d.length_len[i] = u8(d.peek(4))
			d.drop(4)!
		}
		make_table(c_num_lengths, c_length_bits, d.length_len, d.length_table, c_length_table_size)!

		for pos < max_symbol {
			sym :: d.read_length_symbol()!
			if sym == 17 || sym == 18 {
				width := 4
				count := 3
				if sym == 18 {
					width = 6 - fix
					count = 19
				}
				count = count + d.peek(width) + fix
				d.drop(width)!
				for pos < max_symbol && count > 0 {
					d.literal_len[pos] = u8(0)
					pos++
					count--
				}
				continue
			}
			if sym == 19 {
				count := d.peek(1) + 3 + fix
				d.drop_one()!
				next :: d.read_length_symbol()!
				v :: c_delta[int(d.literal_len[pos]) + 17 - next]
				for pos < max_symbol && count > 0 {
					d.literal_len[pos] = v
					pos++
					count--
				}
				continue
			}
			d.literal_len[pos] = c_delta[int(d.literal_len[pos]) + 17 - sym]
			pos++
		}
		fix--
		max_symbol = max_symbol + 512
		if max_symbol != c_num_literals {
			break
		}
	}
	make_table(c_num_literals, c_literal_bits, d.literal_len, d.literal_table, c_literal_table_size)!
	return
}

// read_literal_symbol reads one literal or match symbol.
fn (d &Decoder) read_literal_symbol() !int {
	sym := int(d.literal_table[d.peek(c_literal_bits)])
	if sym >= c_num_literals {
		d.drop(c_literal_bits)!
		steps := 0
		for sym >= c_num_literals {
			sym = int(d.literal_table[(int(d.control) & 1) + (sym << 1)])
			d.drop_one()!
			steps++
			if steps > 16 {
				return error('lzx: literal code went past the end of table', code: c_err_bad_format)
			}
		}
		return sym
	}
	d.drop(int(d.literal_len[sym]))!
	return sym
}

// decrunch decodes symbols until `stop` bytes are in "window", or no block is left.
fn (d &Decoder) decrunch(stop int) ! {
	for d.wpos < stop {
		sym :: d.read_literal_symbol()!
		if sym < 256 {
			d.out[d.wpos] = u8(sym)
			d.wpos++
			continue
		}
		s :: sym - 256

		slot := s & 31
		off := int(c_slot_base[slot])
		extra := int(c_extra_bits[slot])
		if extra >= 3 && d.method == c_method_offsets {
			rest :: extra - 3
			off = off + (d.peek(rest) << 3)
			d.drop(rest)!
			code :: int(d.offset_table[d.peek(c_offset_bits)])
			if code >= c_num_offsets {
				return error('lzx: offset code out of range', code: c_err_bad_format)
			}
			off = off + code
			d.drop(int(d.offset_len[code]))!
		} else {
			off = off + d.peek(extra)
			if off == 0 {
				// Slot 0 with no extra bits repeats the previous offset
				off = d.last_offset
			}
			d.drop(extra)!
		}
		if off < 1 || off > c_window {
			return error('lzx: match offset ${off} outside ${c_window} byte window'@error, code: c_err_bad_format)
		}
		d.last_offset = off

		lslot :: (s >> 5) & 15
		len := int(c_slot_base[lslot]) + 3
		lextra :: int(c_extra_bits[lslot])
		len = len + d.peek(lextra)
		d.drop(lextra)!

		if off > d.wpos {
			return error('lzx: match offset ${off} before start of data'@error, code: c_err_bad_format)
		}
		from :: d.wpos - off
		if off >= len {
			mem.memcpy(d.out + d.wpos, d.out + from, isize(len))
		} else {
			for k in 0..len {
				d.out[d.wpos + k] = d.out[from + k]
			}
		}
		d.wpos = d.wpos + len
	}
	return
}

fn (d &Decoder) produce(want int) ! {
	if d.wpos + d.chunk + c_max_match > d.outcap {
		mem.memcpy(d.out, d.out + (d.wpos - c_window), isize(c_window))
		d.wpos = c_window
	}
	start :: d.wpos
	take :: if want < d.chunk { want } else { d.chunk }
	limit :: d.wpos + take
	for d.wpos < limit {
		if d.block_left <= 0 {
			d.read_block_header()!
			if d.block_left <= 0 {
				return error('lzx: packed data contain block with no bytes left', code: c_err_bad_format)
			}
		}
		stop := d.wpos + d.block_left
		if stop > limit {
			stop = limit
		}
		before :: d.wpos
		d.decrunch(stop)!
		d.block_left = d.block_left - (d.wpos - before)
	}
	d.rpos = start
	d.avail = d.wpos - start
	return
}

pub fn (d &Decoder) read(dst &io.Writer, n u64, name string, index int, count int) !u32 {
	sum := crc.crc32_begin()
	left := n
	for left > u64(0) {
		if d.avail == 0 {
			d.produce(if left > u64(d.chunk) { d.chunk } else { int(left) })!
		}
		take := d.avail
		if u64(take) > left {
			take = int(left)
		}
		sum = crc.crc32_update(sum, d.out + d.rpos, take)
		if dst != nil {
			dst.write(d.out + d.rpos, take)!
		}
		d.rpos = d.rpos + take
		d.avail = d.avail - take
		left = left - u64(take)
	}
	return crc.crc32_end(sum)
}
