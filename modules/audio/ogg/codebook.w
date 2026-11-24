// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import math

c_fast_bits :: 10 // bits of direct Huffman lookup
c_fast_size :: 1 << c_fast_bits
c_fast_mask :: c_fast_size - 1

struct BitReader {
	data &u8
	len  int
	pos  int
	acc  u64
	bits int
	eop  bool // `true` if end of packet
}

fn (b &BitReader) fill() {
	for b.bits <= 56 && b.pos < b.len {
		b.acc |= u64(b.data[b.pos]) << u64(b.bits)
		b.pos++
		b.bits += 8
	}
}

// read_bits returns the next `n` bits, or `0` past the end of the packet. `n` is at most 32.
fn (b &BitReader) read_bits(n int) u32 {
	if n == 0 {
		return 0
	}
	if b.bits < n {
		b.fill()
		if b.bits < n {
			b.eop = true
			b.bits = 0
			b.acc = 0
			return 0
		}
	}
	v :: u32(b.acc & ((u64(1) << u64(n)) - 1))
	b.acc = b.acc >> u64(n)
	b.bits -= n
	return v
}

fn (b &BitReader) read_flag() bool {
	return b.read_bits(1) != 0
}

// BitWriter writes bits least significant bit first.
struct BitWriter {
	buf  []u8
	acc  u64
	bits int
}

fn (b &BitWriter) write_bits(v u32, n int) {
	if n == 0 {
		return
	}
	b.acc |= (u64(v) & ((u64(1) << u64(n)) - 1)) << u64(b.bits)
	b.bits += n
	for b.bits >= 8 {
		b.buf << u8(b.acc & 0xFF)
		b.acc = b.acc >> 8
		b.bits -= 8
	}
}

fn (b &BitWriter) write_flag(v bool) {
	b.write_bits(if v { u32(1) } else { u32(0) }, 1)
}

fn (b &BitWriter) flush_bits() {
	if b.bits > 0 {
		b.buf << u8(b.acc & 0xFF)
	}
	b.acc = 0
	b.bits = 0
}

fn (b &BitWriter) reset() {
	b.buf.clear()
	b.acc = 0
	b.bits = 0
}

// ilog returns the bit count needed to store `v`, or `0` if `v` is `0`.
fn ilog(v int) int {
	n := 0
	x := v
	for x > 0 {
		n++
		x = x >> 1
	}
	return n
}

fn bit_reverse(v u32) u32 {
	n := v
	n = ((n & u32(0xAAAAAAAA)) >> 1) | ((n & u32(0x55555555)) << 1)
	n = ((n & u32(0xCCCCCCCC)) >> 2) | ((n & u32(0x33333333)) << 2)
	n = ((n & u32(0xF0F0F0F0)) >> 4) | ((n & u32(0x0F0F0F0F)) << 4)
	n = ((n & u32(0xFF00FF00)) >> 8) | ((n & u32(0x00FF00FF)) << 8)
	return (n >> 16) | (n << 16)
}

// float32_unpack returns the value of the Vorbis packed float `x`.
fn float32_unpack(x u32) f32 {
	mantissa :: f64(x & u32(0x1FFFFF))
	exponent :: int((x & u32(0x7FE00000)) >> 21)
	v :: mantissa * math.pow(2.0, f64(exponent - 788))
	return if x & u32(0x80000000) != 0 { f32(-v) } else { f32(v) }
}

// float32_pack returns the Vorbis packed float of integer `v`.
fn float32_pack(v int) u32 {
	sign :: if v < 0 { u32(0x80000000) } else { u32(0) }
	mag :: if v < 0 { -v } else { v }
	return sign | (u32(788) << 21) | u32(mag)
}

// lookup1_values returns the largest value count whose `dims` power is at most `entries`.
fn lookup1_values(entries int, dims int) int {
	r := 1
	for {
		p := i64(1)
		for _ in 0..dims {
			p *= i64(r + 1)
			if p > i64(entries) {
				break
			}
		}
		if p > i64(entries) {
			return r
		}
		r++
	}
	return r
}

// Codebook is a Huffman code of `entries` entries.
// If `lookup_type` is not `0`, each entry is a vector of `dims` values.
struct Codebook {
	dims           int
	entries        int
	lookup_type    int
	lengths        []u8 // `0` for unused entries
	codes          []u32 // least significant bit first
	fast           []i16 // entry of the next `c_fast_bits` bits, or `-1` for longer codes
	sorted_codes   []u32 // ascending codes with the most significant bit first
	sorted_entries []int
	values         []f32 // `entries * dims` vector values
}

// assign_codes assigns the codes of `cb.lengths` and returns `false` if the lengths do not make a prefix code.
fn (cb &Codebook) assign_codes() bool {
	available := [33]u32{}
	first := 0
	for first < cb.entries && cb.lengths[first] == 0 {
		first++
	}
	if first == cb.entries {
		return true
	}
	cb.codes[first] = 0
	for i in 1..int(cb.lengths[first]) + 1 {
		available[i] = u32(u64(1) << u64(32 - i))
	}
	for i in first + 1..cb.entries {
		len :: int(cb.lengths[i])
		if len == 0 {
			continue
		}
		z := len
		for z > 0 && available[z] == 0 {
			z--
		}
		if z == 0 {
			return false
		}
		res :: available[z]
		available[z] = 0
		cb.codes[i] = bit_reverse(res)
		for y := len; y > z; y-- {
			available[y] = res + u32(u64(1) << u64(32 - y))
		}
	}
	return true
}

fn (cb &Codebook) build_tables(a mem.Allocator) ! {
	cb.codes = []u32{len: cb.entries, @allocator: a}
	if !cb.assign_codes() {
		return error('ogg: codebook lengths do not make a prefix code')
	}
	cb.fast = []i16{len: c_fast_size, init: -1, @allocator: a}
	used := 0
	for e in 0..cb.entries {
		len :: int(cb.lengths[e])
		if len == 0 {
			continue
		}
		used++
		if len <= c_fast_bits {
			step :: 1 << len
			for i := int(cb.codes[e]); i < c_fast_size; i += step {
				cb.fast[i] = i16(e)
			}
		}
	}
	cb.sorted_codes = []u32{cap: used, @allocator: a}
	cb.sorted_entries = []int{cap: used, @allocator: a}
	for e in 0..cb.entries {
		if cb.lengths[e] == 0 {
			continue
		}
		cb.sorted_codes << bit_reverse(cb.codes[e])
		cb.sorted_entries << e
	}
	sort_codes(&cb.sorted_codes, &cb.sorted_entries)
}

// sort_codes sorts `codes` ascending and moves `entries` in the same order.
fn sort_codes(codes &[]u32, entries &[]int) {
	n :: codes.len
	for i := n / 2 - 1; i >= 0; i-- {
		sift_codes(codes, entries, i, n)
	}
	for end := n - 1; end > 0; end-- {
		swap_codes(codes, entries, 0, end)
		sift_codes(codes, entries, 0, end)
	}
}

// sift_codes sifts the code at `start` down the max heap of the first `end` codes.
fn sift_codes(codes &[]u32, entries &[]int, start int, end int) {
	root := start
	for {
		child := 2 * root + 1
		if child >= end {
			return
		}
		if child + 1 < end && codes[child + 1] > codes[child] {
			child++
		}
		if codes[root] >= codes[child] {
			return
		}
		swap_codes(codes, entries, root, child)
		root = child
	}
}

fn swap_codes(codes &[]u32, entries &[]int, i int, j int) {
	code :: codes[i]
	codes[i] = codes[j]
	codes[j] = code
	entry :: entries[i]
	entries[i] = entries[j]
	entries[j] = entry
}

// decode_entry returns the next entry read from `b`, or `-1` at end of packet.
fn (cb &Codebook) decode_entry(b &BitReader) int {
	if b.bits < 32 {
		b.fill()
	}
	entry := int(cb.fast[int(b.acc & u64(c_fast_mask))])
	if entry < 0 {
		if cb.sorted_codes.len == 0 {
			b.eop = true
			return -1
		}
		code :: bit_reverse(u32(b.acc & u64(0xFFFFFFFF)))
		lo := 0
		hi := cb.sorted_codes.len
		for hi - lo > 1 {
			mid :: (lo + hi) >> 1
			if cb.sorted_codes[mid] <= code {
				lo = mid
			} else {
				hi = mid
			}
		}
		entry = cb.sorted_entries[lo]
	}
	len :: int(cb.lengths[entry])
	if len > b.bits {
		b.eop = true
		b.bits = 0
		b.acc = 0
		return -1
	}
	b.acc = b.acc >> u64(len)
	b.bits -= len
	return entry
}

fn (cb &Codebook) write_entry(b &BitWriter, entry int) {
	b.write_bits(cb.codes[entry], int(cb.lengths[entry]))
}

fn read_codebook(b &BitReader, a mem.Allocator) !Codebook {
	if b.read_bits(24) != u32(0x564342) {
		return error('ogg: bad codebook sync pattern')
	}
	cb := Codebook{}
	cb.dims = int(b.read_bits(16))
	cb.entries = int(b.read_bits(24))
	if cb.dims == 0 && cb.entries != 0 {
		return error('ogg: codebook with zero dimensions')
	}
	cb.lengths = []u8{len: cb.entries, @allocator: a}
	if b.read_flag() {
		// ordered
		entry := 0
		len := int(b.read_bits(5)) + 1
		for entry < cb.entries {
			count :: int(b.read_bits(ilog(cb.entries - entry)))
			if len > 32 || entry + count > cb.entries {
				return error('ogg: bad ordered codebook')
			}
			for i in entry..entry + count {
				cb.lengths[i] = u8(len)
			}
			entry += count
			len++
		}
	} else {
		sparse :: b.read_flag()
		for i in 0..cb.entries {
			if !sparse || b.read_flag() {
				cb.lengths[i] = u8(b.read_bits(5) + 1)
			}
		}
	}
	cb.lookup_type = int(b.read_bits(4))
	if cb.lookup_type == 1 || cb.lookup_type == 2 {
		minimum :: float32_unpack(b.read_bits(32))
		delta :: float32_unpack(b.read_bits(32))
		value_bits :: int(b.read_bits(4)) + 1
		sequence_p :: b.read_flag()
		lookup_values :: if cb.lookup_type == 1 {
			lookup1_values(cb.entries, cb.dims)
		} else {
			cb.entries * cb.dims
		}
		mults := []u32{len: lookup_values, @allocator: a}
		for i in 0..lookup_values {
			mults[i] = b.read_bits(value_bits)
		}
		cb.values = []f32{len: cb.entries * cb.dims, @allocator: a}
		for e in 0..cb.entries {
			last := f32(0.0)
			divisor := i64(1)
			for k in 0..cb.dims {
				off :: if cb.lookup_type == 1 {
					int((i64(e) / divisor) % i64(lookup_values))
				} else {
					e * cb.dims + k
				}
				v :: f32(mults[off]) * delta + minimum + last
				if sequence_p {
					last = v
				}
				cb.values[e * cb.dims + k] = v
				divisor *= i64(lookup_values)
			}
		}
	} else if cb.lookup_type != 0 {
		return error('ogg: unknown codebook lookup type ${cb.lookup_type}'@error)
	}
	if b.eop {
		return error('ogg: truncated codebook')
	}
	cb.build_tables(a)!
	return cb
}
