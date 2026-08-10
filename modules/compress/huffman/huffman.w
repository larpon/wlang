// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

pub c_max_code_bits :: 16

pub c_err_bad_table :: 3

pub c_err_alloc :: 6

// reverse_bits returns the low `n` bits of `v`, reversed.
pub fn reverse_bits(v int, n int) int {
	r := 0
	x := v
	for _ in 0..n {
		r = (r << 1) | (x & 1)
		x = x >> 1
	}
	return r
}

// Decode represents a *decoded* Huffman tree
//
// NOTE: tables are currently heap allocated and not fixed-size arrays because W's bytecode VM's stack...
pub struct Decode {
	count     &u16
	symbol    &u16
	fast      &u16

	cap       int // largest table alphabet
	fast_bits int
	fast_size int
	fast_mask u16
	maxlen    int
	single    int
	reversed  bool // stream is significant bit first

	allocator mem.Allocator
}

// new_decode returns a new heap allocated `Decode`.
pub fn new_decode(cap int, fast_bits int, reversed bool, a mem.Allocator) !&Decode {
	alloc :: __pick_allocator(a, context.@allocator)
	size :: 1 << fast_bits
	count := &u16(alloc.alloc(u64(c_max_code_bits + 2) * u64(2)))
	symbol := &u16(alloc.alloc(u64(cap) * u64(2)))
	fast := &u16(alloc.alloc(u64(size) * u64(2)))
	h := &Decode{
		count:      count
		symbol:     symbol
		fast:       fast
		cap:        cap
		fast_bits:  fast_bits
		fast_size:  size
		fast_mask:  u16(size - 1)
		maxlen:     0
		single:     -1
		reversed:   reversed
		allocator:  alloc
		@allocator: alloc
	}
	if count == nil || symbol == nil || fast == nil {
		h.free()
		return error('huffman: failed to allocate decoding table of ${cap} symbols'@error, code: c_err_alloc)
	}
	return h
}

// free releases `h`'s resources and `h` itself.
pub fn (h &Decode) free() {
	a :: h.allocator
	if h.count != nil {
		a.free(h.count)
		h.count = nil
	}
	if h.symbol != nil {
		a.free(h.symbol)
		h.symbol = nil
	}
	if h.fast != nil {
		a.free(h.fast)
		h.fast = nil
	}
	a.free(h)
}

pub fn (h &Decode) set_single(sym int) {
	h.single = sym
	h.maxlen = 0
}

pub fn (h &Decode) build(lengths &u8, n int) ! {
	if n > h.cap {
		return error('huffman: ${n} symbols does not fit the table built for ${h.cap}'@error, code: c_err_bad_table)
	}
	h.single = -1
	for i in 0..c_max_code_bits + 2 {
		h.count[i] = u16(0)
	}
	for s in 0..n {
		l :: int(lengths[s])
		if l > c_max_code_bits {
			return error('huffman: code is ${l} bits. Only ${c_max_code_bits} is allowed'@error, code: c_err_bad_table)
		}
		h.count[l] = h.count[l] + u16(1)
	}
	if int(h.count[0]) == n {
		// No codes at all
		h.maxlen = 0
		for i in 0..h.fast_size {
			h.fast[i] = u16(0)
		}
		return
	}

	left := 1
	for l in 1..c_max_code_bits + 1 {
		left = left << 1
		left = left - int(h.count[l])
		if left < 0 {
			return error('huffman: table of ${n} symbols is overused'@error, code: c_err_bad_table)
		}
	}

	offs := [18]u16{}
	offs[1] = u16(0)
	for l in 1..c_max_code_bits {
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

	total :: n - int(h.count[0])
	if left > 0 && total != 1 {
		return error('huffman: incomplete table of ${n} symbols. Missing ${left} symbols'@error, code: c_err_bad_table)
	}

	for i in 0..h.fast_size {
		h.fast[i] = u16(0)
	}
	code := 0
	idx := 0
	for l in 1..c_max_code_bits + 1 {
		cnt :: int(h.count[l])
		for _ in 0..cnt {
			sym :: h.symbol[idx]
			idx++
			if l <= h.fast_bits {
				packed :: u16(l << h.fast_bits) | sym
				if h.reversed {
					// Read least significant bit first
					rev :: reverse_bits(code, l)
					step :: 1 << l
					j := rev
					for j < h.fast_size {
						h.fast[j] = packed
						j = j + step
					}
				} else {
					shift :: h.fast_bits - l
					start :: code << shift
					for j in start..start + (1 << shift) {
						h.fast[j] = packed
					}
				}
			}
			code++
		}
		code = code << 1
	}
	return
}

// Enc can build one Huffman code from a symbol frequencies.
//
// NOTE: tables are currently heap allocated and not fixed-size arrays because W's bytecode VM's stack...
pub struct Enc {
	freq       &u32
	len        &u8
	code       &u16

	tfreq      &u32 // tree's frequencies
	tparent    &u16
	order      &u16

	blcount    &u16
	nextcode   &u16
	hist       int

	cap        int // largest alphabet
	n          int // alphabet size
	maxlen     int // longest code length used
	single     int // single symbol, `-1` if more than one
	reversed   bool // output codes (least significant bit first)
	has_single bool

	allocator  mem.Allocator
}

@[params]
pub struct EncOptions {
	allocator  mem.Allocator
	reversed   bool // reverse bits so code is least significant bit (DEFLATE order)
	has_single bool
}

// new_enc returns a new heap allocated `Enc` builder instance ready for encoding an alphabet >= `cap` symbols.
pub fn new_enc(cap int, opts EncOptions) !&Enc {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	freq := &u32(alloc.alloc(u64(cap) * u64(4)))
	len := &u8(alloc.alloc(u64(cap)))
	code := &u16(alloc.alloc(u64(cap) * u64(2)))
	tfreq := &u32(alloc.alloc(u64(2 * cap) * u64(4)))
	tparent := &u16(alloc.alloc(u64(2 * cap) * u64(2)))
	order := &u16(alloc.alloc(u64(cap) * u64(2)))
	hist :: if cap > c_max_code_bits { cap + 2 } else { c_max_code_bits + 2 }
	blcount := &u16(alloc.alloc(u64(hist) * u64(2)))
	nextcode := &u16(alloc.alloc(u64(hist) * u64(2)))
	h := &Enc{
		freq:       freq
		len:        len
		code:       code
		tfreq:      tfreq
		tparent:    tparent
		order:      order
		blcount:    blcount
		nextcode:   nextcode
		hist:       hist
		cap:        cap
		n:          0
		maxlen:     0
		single:     -1
		reversed:   opts.reversed
		has_single: opts.has_single
		allocator:  alloc
		@allocator: alloc
	}
	if freq == nil || len == nil || code == nil || tfreq == nil || tparent == nil || order == nil || blcount == nil
		|| nextcode == nil {
		h.free()
		return error('huffman: can not allocate encoding table of ${cap} symbols'@error, code: c_err_alloc)
	}
	return h
}

// free releases `h`'s resources and `h` itself.
pub fn (h &Enc) free() {
	a :: h.allocator
	if h.freq != nil {
		a.free(h.freq)
		h.freq = nil
	}
	if h.len != nil {
		a.free(h.len)
		h.len = nil
	}
	if h.code != nil {
		a.free(h.code)
		h.code = nil
	}
	if h.tfreq != nil {
		a.free(h.tfreq)
		h.tfreq = nil
	}
	if h.tparent != nil {
		a.free(h.tparent)
		h.tparent = nil
	}
	if h.order != nil {
		a.free(h.order)
		h.order = nil
	}
	if h.blcount != nil {
		a.free(h.blcount)
		h.blcount = nil
	}
	if h.nextcode != nil {
		a.free(h.nextcode)
		h.nextcode = nil
	}
	a.free(h)
}

pub fn (h &Enc) clear_freq(n int) {
	h.n = n
	for i in 0..n {
		h.freq[i] = u32(0)
	}
}

fn (h &Enc) sort_by_freq() int {
	m := 0
	for s in 0..h.n {
		if h.freq[s] != u32(0) {
			h.order[m] = u16(s)
			m++
		}
	}
	i := 1
	for i < m {
		sym :: h.order[i]
		f :: h.freq[int(sym)]
		j := i - 1
		for j >= 0 && (h.freq[int(h.order[j])] > f || (h.freq[int(h.order[j])] == f && h.order[j] > sym)) {
			h.order[j + 1] = h.order[j]
			j--
		}
		h.order[j + 1] = sym
		i++
	}
	return m
}

fn (h &Enc) limit_lengths(m int, maxbits int) {
	top :: h.hist
	for i in 0..top {
		h.blcount[i] = u16(0)
	}
	for i in 0..m {
		l :: int(h.len[int(h.order[i])])
		h.blcount[l] = h.blcount[l] + u16(1)
	}
	overflow := 0
	for l in maxbits + 1..top {
		overflow = overflow + int(h.blcount[l])
	}
	if overflow == 0 {
		return
	}
	for l in maxbits + 1..top {
		h.blcount[maxbits] = h.blcount[maxbits] + h.blcount[l]
		h.blcount[l] = u16(0)
	}

	total := u64(0)
	for l in 1..maxbits + 1 {
		total = total + (u64(h.blcount[l]) << u64(maxbits - l))
	}
	target :: u64(1) << u64(maxbits)
	for total > target {
		bits := maxbits - 1
		for bits > 0 && h.blcount[bits] == u16(0) {
			bits--
		}
		if bits == 0 {
			break
		}
		h.blcount[bits] = h.blcount[bits] - u16(1)
		h.blcount[bits + 1] = h.blcount[bits + 1] + u16(2)
		h.blcount[maxbits] = h.blcount[maxbits] - u16(1)
		total = total - u64(1)
	}

	idx := m - 1
	for l in 1..maxbits + 1 {
		c := int(h.blcount[l])
		for c > 0 && idx >= 0 {
			h.len[int(h.order[idx])] = u8(l)
			idx--
			c--
		}
	}
	h.maxlen = maxbits
}

pub fn (h &Enc) assign_codes() {
	top :: h.hist
	for i in 0..top {
		h.blcount[i] = u16(0)
	}
	for s in 0..h.n {
		l :: int(h.len[s])
		h.blcount[l] = h.blcount[l] + u16(1)
	}
	h.blcount[0] = u16(0)
	code := 0
	for l in 1..top {
		code = (code + int(h.blcount[l - 1])) << 1
		h.nextcode[l] = u16(code)
	}
	for s in 0..h.n {
		l :: int(h.len[s])
		if l != 0 {
			h.code[s] = if h.reversed {
				u16(reverse_bits(int(h.nextcode[l]), l))
			} else {
				h.nextcode[l]
			}
			h.nextcode[l] = h.nextcode[l] + u16(1)
		} else {
			h.code[s] = u16(0)
		}
	}
}

// build builds frequencies to code lengths and codes using max `maxbits` bits.
pub fn (h &Enc) build(maxbits int) {
	for s in 0..h.n {
		h.len[s] = u8(0)
		h.code[s] = u16(0)
	}
	h.maxlen = 0
	h.single = -1
	m := h.sort_by_freq()
	if h.has_single {
		if m <= 1 {
			h.single = if m == 1 { int(h.order[0]) } else { 0 }
			return
		}
	} else {
		if m == 0 {
			h.freq[0] = u32(1)
			h.freq[1] = u32(1)
			m = h.sort_by_freq()
		}
		if m == 1 {
			s0 :: int(h.order[0])
			h.len[s0] = u8(1)
			other :: if s0 == 0 { 1 } else { 0 }
			h.len[other] = u8(1)
			h.maxlen = 1
			h.assign_codes()
			return
		}
	}

	for i in 0..m {
		h.tfreq[i] = h.freq[int(h.order[i])]
	}
	nodes := m
	leaf := 0
	inode := m // first internal node
	next_in := m // next internal node
	for nodes < 2 * m - 1 {
		// smallest
		a := 0
		if leaf < m && (next_in >= inode || h.tfreq[leaf] <= h.tfreq[next_in]) {
			a = leaf
			leaf++
		} else {
			a = next_in
			next_in++
		}
		// second smallest
		b := 0
		if leaf < m && (next_in >= inode || h.tfreq[leaf] <= h.tfreq[next_in]) {
			b = leaf
			leaf++
		} else {
			b = next_in
			next_in++
		}
		h.tfreq[inode] = h.tfreq[a] + h.tfreq[b]
		h.tparent[a] = u16(inode)
		h.tparent[b] = u16(inode)
		inode++
		nodes++
	}
	root :: inode - 1
	h.tparent[root] = u16(root)

	maxlen := 0
	for i in 0..m {
		d := 0
		p := i
		for p != root {
			p = int(h.tparent[p])
			d++
		}
		h.len[int(h.order[i])] = u8(d)
		if d > maxlen {
			maxlen = d
		}
	}
	h.maxlen = maxlen
	if maxlen > maxbits {
		h.limit_lengths(m, maxbits)
	}
	h.assign_codes()
}

pub fn (h &Enc) used_codes(minimum int) int {
	n := h.n
	for n > minimum && h.len[n - 1] == u8(0) {
		n--
	}
	return n
}

pub fn (h &Enc) cost() u64 {
	n := u64(0)
	for s in 0..h.n {
		if h.freq[s] != u32(0) {
			n = n + u64(h.freq[s]) * u64(h.len[s])
		}
	}
	return n
}
