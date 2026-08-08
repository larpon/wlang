// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import io

$import mem
$import hash.crc

c_hash_bits :: 15

c_hash_size :: 1 << c_hash_bits

c_hash_mask :: c_hash_size - 1

c_hash_shift :: (c_hash_bits + c_min_match - 1) / c_min_match

c_win_mask :: c_window_size - 1

c_min_lookahead :: c_max_match + c_min_match + 1

c_sym_max :: 16384

c_out_buf_size :: 64 * 1024

c_lvl_good :: [10]u16{0, 4, 4, 4, 4, 8, 8, 8, 32, 32}

c_lvl_lazy :: [10]u16{0, 4, 5, 6, 4, 16, 16, 32, 128, 258}

c_lvl_nice :: [10]u16{0, 8, 16, 32, 16, 32, 128, 128, 258, 258}

c_lvl_chain :: [10]u16{0, 4, 8, 32, 16, 32, 128, 256, 1024, 4096}

c_fast_level_max :: 3

c_clen_max_bits :: 7

c_end_of_block :: 256

struct HuffEnc {
	freq    [c_max_symbols]u32
	len     [c_max_symbols]u8
	code    [c_max_symbols]u16

	tfreq   [2 * c_max_symbols]u32
	tparent [2 * c_max_symbols]u16
	order   [c_max_symbols]u16
	blcount [16]u16

	n       int // alphabet size
	maxlen  int // longest code length actually used
}

fn (h &HuffEnc) clear_freq(n int) {
	h.n = n
	for i in 0..n {
		h.freq[i] = u32(0)
	}
}

fn (h &HuffEnc) sort_by_freq() int {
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

// limit_lengths forces every code to `maxbits` or fewer while keeping the code *complete*.
fn (h &HuffEnc) limit_lengths(m int, maxbits int) {
	for i in 0..16 {
		h.blcount[i] = u16(0)
	}
	for i in 0..m {
		l :: int(h.len[int(h.order[i])])
		h.blcount[l] = h.blcount[l] + u16(1)
	}
	overflow := 0
	for l in maxbits + 1..16 {
		overflow = overflow + int(h.blcount[l])
	}
	if overflow == 0 {
		return
	}
	for l in maxbits + 1..16 {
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

fn (h &HuffEnc) assign_codes() {
	for i in 0..16 {
		h.blcount[i] = u16(0)
	}
	for s in 0..h.n {
		l :: int(h.len[s])
		h.blcount[l] = h.blcount[l] + u16(1)
	}
	h.blcount[0] = u16(0)
	next := [16]u16{}
	code := 0
	for l in 1..16 {
		code = (code + int(h.blcount[l - 1])) << 1
		next[l] = u16(code)
	}
	for s in 0..h.n {
		l :: int(h.len[s])
		if l != 0 {
			h.code[s] = u16(reverse_bits(int(next[l]), l))
			next[l] = next[l] + u16(1)
		} else {
			h.code[s] = u16(0)
		}
	}
}

fn (h &HuffEnc) build(maxbits int) {
	for s in 0..h.n {
		h.len[s] = u8(0)
	}
	m := h.sort_by_freq()
	if m == 0 {
		h.freq[0] = u32(1)
		h.freq[1] = u32(1)
		m = h.sort_by_freq()
	}
	if m == 1 {
		s0 :: int(h.order[0])
		h.len[s0] = u8(1)
		other := if s0 == 0 { 1 } else { 0 }
		h.len[other] = u8(1)
		h.maxlen = 1
		h.assign_codes()
		return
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

fn (h &HuffEnc) cost() u64 {
	n := u64(0)
	for s in 0..h.n {
		if h.freq[s] != u32(0) {
			n = n + u64(h.freq[s]) * u64(h.len[s])
		}
	}
	return n
}

pub struct Deflater {
	src          &io.Reader
	src_at       u64
	src_end      u64

	dst          &io.Writer

	bitbuf       u64
	bitcnt       int
	obuf         &u8
	olen         int

	// Sliding window
	win          &u8
	wincap       int
	winlen       int // (valid) bytes in `win`
	strstart     int // current position being matched
	lookahead    int // (valid) bytes at, or after, `strstart`
	block_start  int
	ins_h        int

	head         &u32
	prev         &u16

	match_start  int
	match_length int
	match_avail  bool

	level        int
	cfg_good     int
	cfg_lazy     int
	cfg_nice     int
	cfg_chain    int

	sym_lit      &u16
	sym_dist     &u16
	sym_n        int

	lit          &HuffEnc
	dist         &HuffEnc
	clen         &HuffEnc

	rle_sym      &u8
	rle_ext      &u8
	rle_n        int

	crc          u32
	total_in     u64
	total_out    u64

	opts         Options
	entry        string
	index        int
	count        int
	expected     u64 // uncompressed total, if known, for progress reporting
	allocator    mem.Allocator
}

// new_deflater builds a compressor writing to `dst`.
pub fn new_deflater(dst &io.Writer, opts Options) !&Deflater {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	level := opts.level
	if level < 0 {
		level = 0
	}
	if level > 9 {
		level = 9
	}
	wincap :: 2 * c_window_size + c_max_match
	win := &u8(alloc.alloc(u64(wincap)))
	head := &u32(alloc.alloc(u64(c_hash_size) * u64(4)))
	prev := &u16(alloc.alloc(u64(c_window_size) * u64(2)))
	obuf := &u8(alloc.alloc(u64(c_out_buf_size)))
	sym_lit := &u16(alloc.alloc(u64(c_sym_max) * u64(2)))
	sym_dist := &u16(alloc.alloc(u64(c_sym_max) * u64(2)))
	rle_sym := &u8(alloc.alloc(u64(c_max_symbols + c_num_dist_codes)))
	rle_ext := &u8(alloc.alloc(u64(c_max_symbols + c_num_dist_codes)))
	if win == nil || head == nil || prev == nil || obuf == nil || sym_lit == nil || sym_dist == nil || rle_sym == nil
		|| rle_ext == nil {
		return error('zip: cannot allocate the compression buffers', code: c_err_io)
	}
	return &Deflater{
		src:          nil
		src_at:       u64(0)
		src_end:      u64(0)
		dst:          dst
		bitbuf:       u64(0)
		bitcnt:       0
		obuf:         obuf
		olen:         0
		win:          win
		wincap:       wincap
		winlen:       0
		strstart:     0
		lookahead:    0
		block_start:  0
		ins_h:        0
		head:         head
		prev:         prev
		match_start:  0
		match_length: c_min_match - 1
		match_avail:  false
		level:        level
		cfg_good:     int(c_lvl_good[level])
		cfg_lazy:     int(c_lvl_lazy[level])
		cfg_nice:     int(c_lvl_nice[level])
		cfg_chain:    int(c_lvl_chain[level])
		sym_lit:      sym_lit
		sym_dist:     sym_dist
		sym_n:        0
		lit:          &HuffEnc{
			@allocator: alloc
		}
		dist:         &HuffEnc{
			@allocator: alloc
		}
		clen:         &HuffEnc{
			@allocator: alloc
		}
		rle_sym:      rle_sym
		rle_ext:      rle_ext
		rle_n:        0
		crc:          crc.crc32_begin()
		total_in:     u64(0)
		total_out:    u64(0)
		opts:         opts
		entry:        ''
		index:        -1
		count:        0
		expected:     u64(0)
		allocator:    alloc
		@allocator:   alloc
	}
}

// reset points the compressor at `[at, at + len)` of `src` and clears all state.
pub fn (d &Deflater) reset(src &io.Reader, at u64, len u64) {
	d.src = src
	d.src_at = at
	d.src_end = at + len
	d.expected = len
	d.bitbuf = u64(0)
	d.bitcnt = 0
	d.olen = 0
	d.winlen = 0
	d.strstart = 0
	d.lookahead = 0
	d.block_start = 0
	d.ins_h = 0
	d.match_start = 0
	d.match_length = c_min_match - 1
	d.match_avail = false
	d.sym_n = 0
	d.crc = crc.crc32_begin()
	d.total_in = u64(0)
	d.total_out = u64(0)
	mem.memset(d.head, 0, isize(c_hash_size) * isize(4))
}

// label labels the stream for progress reports.
pub fn (d &Deflater) label(name string, index int, count int) {
	d.entry = name
	d.index = index
	d.count = count
}

// crc32 returns the CRC-32 of input since the last `reset`.
pub fn (d &Deflater) crc32() u32 {
	return crc.crc32_end(d.crc)
}

// bytes_in returns how many uncompressed bytes were processed since the last `reset`.
pub fn (d &Deflater) bytes_in() u64 {
	return d.total_in
}

// bytes_out returns how many compressed bytes were produced since the last `reset`.
pub fn (d &Deflater) bytes_out() u64 {
	return d.total_out
}

// free releases the compressor's buffers and `d` itself.
pub fn (d &Deflater) free() {
	a :: d.allocator
	if d.win != nil {
		a.free(d.win)
		d.win = nil
	}
	if d.head != nil {
		a.free(d.head)
		d.head = nil
	}
	if d.prev != nil {
		a.free(d.prev)
		d.prev = nil
	}
	if d.obuf != nil {
		a.free(d.obuf)
		d.obuf = nil
	}
	if d.sym_lit != nil {
		a.free(d.sym_lit)
		d.sym_lit = nil
	}
	if d.sym_dist != nil {
		a.free(d.sym_dist)
		d.sym_dist = nil
	}
	if d.rle_sym != nil {
		a.free(d.rle_sym)
		d.rle_sym = nil
	}
	if d.rle_ext != nil {
		a.free(d.rle_ext)
		d.rle_ext = nil
	}
	if d.lit != nil {
		a.free(d.lit)
		d.lit = nil
	}
	if d.dist != nil {
		a.free(d.dist)
		d.dist = nil
	}
	if d.clen != nil {
		a.free(d.clen)
		d.clen = nil
	}
	a.free(d)
}

fn (d &Deflater) out_flush() ! {
	if d.olen > 0 {
		d.dst.write(d.obuf, d.olen)!
		d.total_out = d.total_out + u64(d.olen)
		d.olen = 0
	}
	return
}

c_put_bits_max_drain :: 12

fn (d &Deflater) reserve(need int) ! {
	if d.olen + need > c_out_buf_size {
		d.out_flush()!
	}
	return
}

// put_bits appends the low `n` bits of `v` to the output, least significant bit first.
// NOTE: caller must reserve enough space (See `reserve`)
fn (d &Deflater) put_bits(v int, n int) {
	d.bitbuf = d.bitbuf | (u64(v) << u64(d.bitcnt))
	d.bitcnt = d.bitcnt + n
	for d.bitcnt >= 8 {
		d.obuf[d.olen] = u8(d.bitbuf & u64(0xFF))
		d.olen++
		d.bitbuf = d.bitbuf >> u64(8)
		d.bitcnt = d.bitcnt - 8
	}
}

fn (d &Deflater) align() ! {
	if d.bitcnt > 0 {
		d.reserve(c_put_bits_max_drain)!
		d.put_bits(0, 8 - d.bitcnt)
	}
	return
}

fn (d &Deflater) update_hash(b u8) {
	d.ins_h = ((d.ins_h << c_hash_shift) ^ int(b)) & c_hash_mask
}

fn (d &Deflater) fill_window() ! {
	for {
		if d.lookahead >= c_min_lookahead {
			return
		}
		if d.src_at >= d.src_end {
			// No more input
			return
		}
		if d.wincap - d.winlen < c_max_match && d.strstart >= c_window_size {
			mem.memcpy(d.win, d.win + c_window_size, isize(d.winlen - c_window_size))
			d.winlen = d.winlen - c_window_size
			d.strstart = d.strstart - c_window_size
			d.match_start = d.match_start - c_window_size
			d.block_start = d.block_start - c_window_size
			for i in 0..c_hash_size {
				h :: int(d.head[i])
				d.head[i] = if h >= c_window_size { u32(h - c_window_size) } else { u32(0) }
			}
			for i in 0..c_window_size {
				pv :: int(d.prev[i])
				d.prev[i] = if pv >= c_window_size { u16(pv - c_window_size) } else { u16(0) }
			}
		}
		want := d.wincap - d.winlen
		if want <= 0 {
			return
		}
		left :: d.src_end - d.src_at
		if u64(want) > left {
			want = int(left)
		}
		d.src.read_at(d.src_at, d.win + d.winlen, want)!
		d.crc = crc.crc32_update(d.crc, d.win + d.winlen, want)
		d.src_at = d.src_at + u64(want)
		d.total_in = d.total_in + u64(want)
		d.winlen = d.winlen + want
		d.lookahead = d.winlen - d.strstart
	}
	return
}

fn (d &Deflater) insert_string(pos int) int {
	d.update_hash(d.win[pos + c_min_match - 1])
	prev_head :: int(d.head[d.ins_h])
	d.prev[pos & c_win_mask] = u16(prev_head)
	d.head[d.ins_h] = u32(pos)
	return prev_head
}

fn first_diff_byte(x u64) int {
	n := 0
	v := x
	for (v & u64(0xFF)) == u64(0) {
		v = v >> u64(8)
		n++
	}
	return n
}

fn (d &Deflater) longest_match(cur int) int {
	scan :: d.strstart
	max_len := d.lookahead
	if max_len > c_max_match {
		max_len = c_max_match
	}
	if max_len < c_min_match {
		return 0
	}
	best := d.match_length
	if best < c_min_match - 1 {
		best = c_min_match - 1
	}
	if best >= max_len {
		return 0
	}
	chain := d.cfg_chain
	if best >= d.cfg_good {
		chain = chain >> 2
	}
	nice := d.cfg_nice
	if nice > max_len {
		nice = max_len
	}
	limit := 0
	if scan > c_window_size {
		limit = scan - c_window_size
	}
	m := cur
	found := 0
	for chain > 0 && m > limit {
		chain--
		if d.win[m + best] != d.win[scan + best] {
			m = int(d.prev[m & c_win_mask])
			continue
		}
		l := 0
		lim :: max_len - 8
		split := false
		for l <= lim {
			x :: *&u64(d.win + (m + l)) ^ *&u64(d.win + (scan + l))
			if x != u64(0) {
				l = l + first_diff_byte(x)
				split = true
				break
			}
			l = l + 8
		}
		if !split {
			for l < max_len && d.win[m + l] == d.win[scan + l] {
				l++
			}
		}
		if l > best {
			best = l
			found = l
			d.match_start = m
			if l >= nice {
				break
			}
			if best >= max_len {
				break
			}
		}
		m = int(d.prev[m & c_win_mask])
	}
	if found < c_min_match {
		return 0
	}
	return found
}

fn (d &Deflater) record_lit(b u8) bool {
	d.sym_lit[d.sym_n] = u16(b)
	d.sym_dist[d.sym_n] = u16(0)
	d.sym_n++
	d.lit.freq[int(b)] = d.lit.freq[int(b)] + u32(1)
	return d.sym_n >= c_sym_max
}

fn (d &Deflater) record_match(dist int, len int) bool {
	d.sym_lit[d.sym_n] = u16(len - c_min_match)
	d.sym_dist[d.sym_n] = u16(dist)
	d.sym_n++
	lc :: int(c_length_code[len])
	d.lit.freq[257 + lc] = d.lit.freq[257 + lc] + u32(1)
	dc :: int(dist_code(dist))
	d.dist.freq[dc] = d.dist.freq[dc] + u32(1)
	return d.sym_n >= c_sym_max
}

pub c_length_code_len :: 259

pub c_dist_code_len :: 512

// length_code_table returns the table mapping a match length to its literal/length code index.
pub fn length_code_table() [c_length_code_len]u8 {
	out := [c_length_code_len]u8{}
	for i in 0..29 {
		base :: int(c_length_base[i])
		span :: 1 << int(c_length_extra[i])
		for l in base..base + span {
			if l < c_length_code_len {
				out[l] = u8(i)
			}
		}
	}
	out[c_max_match] = u8(28)
	return out
}

pub fn dist_code_table() [c_dist_code_len]u8 {
	out := [c_dist_code_len]u8{}
	for i in 0..30 {
		base :: int(c_dist_base[i])
		span :: 1 << int(c_dist_extra[i])
		for d in base..base + span {
			if d > c_window_size {
				break
			}
			if d <= 256 {
				out[d - 1] = u8(i)
			} else {
				out[256 + ((d - 1) >> 7)] = u8(i)
			}
		}
	}
	return out
}

fn dist_code(dist int) u8 {
	if dist <= 256 {
		return c_dist_code[dist - 1]
	}
	return c_dist_code[256 + ((dist - 1) >> 7)]
}

fn (d &Deflater) scan_tree(lit_codes int, dist_codes int) {
	d.clen.clear_freq(c_num_clen_codes)
	d.rle_n = 0
	total :: lit_codes + dist_codes
	i := 0
	for i < total {
		cur := if i < lit_codes { int(d.lit.len[i]) } else { int(d.dist.len[i - lit_codes]) }
		run := 1
		for i + run < total {
			nxt := if i + run < lit_codes {
				int(d.lit.len[i + run])
			} else {
				int(d.dist.len[i + run - lit_codes])
			}
			if nxt != cur {
				break
			}
			run++
		}
		if cur == 0 {
			for run >= 11 {
				n := run
				if n > 138 {
					n = 138
				}
				d.rle_sym[d.rle_n] = u8(18)
				d.rle_ext[d.rle_n] = u8(n - 11)
				d.rle_n++
				d.clen.freq[18] = d.clen.freq[18] + u32(1)
				run = run - n
				i = i + n
			}
			for run >= 3 {
				n := run
				if n > 10 {
					n = 10
				}
				d.rle_sym[d.rle_n] = u8(17)
				d.rle_ext[d.rle_n] = u8(n - 3)
				d.rle_n++
				d.clen.freq[17] = d.clen.freq[17] + u32(1)
				run = run - n
				i = i + n
			}
			for run > 0 {
				d.rle_sym[d.rle_n] = u8(0)
				d.rle_ext[d.rle_n] = u8(0)
				d.rle_n++
				d.clen.freq[0] = d.clen.freq[0] + u32(1)
				run--
				i++
			}
			continue
		}
		d.rle_sym[d.rle_n] = u8(cur)
		d.rle_ext[d.rle_n] = u8(0)
		d.rle_n++
		d.clen.freq[cur] = d.clen.freq[cur] + u32(1)
		run--
		i++
		for run >= 3 {
			n := run
			if n > 6 {
				n = 6
			}
			d.rle_sym[d.rle_n] = u8(16)
			d.rle_ext[d.rle_n] = u8(n - 3)
			d.rle_n++
			d.clen.freq[16] = d.clen.freq[16] + u32(1)
			run = run - n
			i = i + n
		}
		for run > 0 {
			d.rle_sym[d.rle_n] = u8(cur)
			d.rle_ext[d.rle_n] = u8(0)
			d.rle_n++
			d.clen.freq[cur] = d.clen.freq[cur] + u32(1)
			run--
			i++
		}
	}
}

fn clen_extra_bits(sym u8) int {
	if sym == u8(16) {
		return 2
	}
	if sym == u8(17) {
		return 3
	}
	if sym == u8(18) {
		return 7
	}
	return 0
}

fn used_codes(h &HuffEnc, minimum int) int {
	n := h.n
	for n > minimum && h.len[n - 1] == u8(0) {
		n--
	}
	return n
}

fn (d &Deflater) send_symbols() ! {
	per_symbol :: 4 * c_put_bits_max_drain
	for i in 0..d.sym_n {
		d.reserve(per_symbol)!
		dist :: int(d.sym_dist[i])
		v :: int(d.sym_lit[i])
		if dist == 0 {
			d.put_bits(int(d.lit.code[v]), int(d.lit.len[v]))
			continue
		}
		len :: v + c_min_match
		lc :: int(c_length_code[len])
		sym :: 257 + lc
		d.put_bits(int(d.lit.code[sym]), int(d.lit.len[sym]))
		xb :: int(c_length_extra[lc])
		if xb != 0 {
			d.put_bits(len - int(c_length_base[lc]), xb)
		}
		dc :: int(dist_code(dist))
		d.put_bits(int(d.dist.code[dc]), int(d.dist.len[dc]))
		dxb :: int(c_dist_extra[dc])
		if dxb != 0 {
			d.put_bits(dist - int(c_dist_base[dc]), dxb)
		}
	}
	d.reserve(c_put_bits_max_drain)!
	d.put_bits(int(d.lit.code[c_end_of_block]), int(d.lit.len[c_end_of_block]))
	return
}

fn (d &Deflater) static_cost() u64 {
	bits := u64(0)
	for s in 0..288 {
		f :: u64(d.lit.freq[s])
		if f == u64(0) {
			continue
		}
		l := if s < 144 {
			u64(8)
		} else if s < 256 {
			u64(9)
		} else if s < 280 {
			u64(7)
		} else {
			u64(8)
		}
		bits = bits + f * l
	}
	bits = bits + u64(7)
	for dc in 0..c_num_dist_codes {
		f :: u64(d.dist.freq[dc])
		if f != u64(0) {
			bits = bits + f * u64(5)
		}
	}
	for lc in 0..29 {
		f :: u64(d.lit.freq[257 + lc])
		if f != u64(0) {
			bits = bits + f * u64(c_length_extra[lc])
		}
	}
	for dc in 0..c_num_dist_codes {
		f :: u64(d.dist.freq[dc])
		if f != u64(0) && dc < 30 {
			bits = bits + f * u64(c_dist_extra[dc])
		}
	}
	return bits
}

fn (d &Deflater) extra_bits() u64 {
	bits := u64(0)
	for lc in 0..29 {
		f :: u64(d.lit.freq[257 + lc])
		if f != u64(0) {
			bits = bits + f * u64(c_length_extra[lc])
		}
	}
	for dc in 0..c_num_dist_codes {
		if dc < 30 {
			f :: u64(d.dist.freq[dc])
			if f != u64(0) {
				bits = bits + f * u64(c_dist_extra[dc])
			}
		}
	}
	return bits
}

// build_fixed loads fixed Huffman code lengths of RFC 1951 3.2.6 into `lit`/`dist`.
fn (d &Deflater) build_fixed() {
	for s in 0..144 {
		d.lit.len[s] = u8(8)
	}
	for s in 144..256 {
		d.lit.len[s] = u8(9)
	}
	for s in 256..280 {
		d.lit.len[s] = u8(7)
	}
	for s in 280..288 {
		d.lit.len[s] = u8(8)
	}
	d.lit.n = 288
	d.lit.assign_codes()
	for s in 0..c_num_dist_codes {
		d.dist.len[s] = u8(5)
	}
	d.dist.n = c_num_dist_codes
	d.dist.assign_codes()
}

fn (d &Deflater) send_stored(from int, len int, last bool) ! {
	d.reserve(2 * c_put_bits_max_drain)!
	d.put_bits(if last { 1 } else { 0 }, 1)
	d.put_bits(0, 2)
	d.align()!
	d.reserve(2 * c_put_bits_max_drain)!
	d.put_bits(len & 0xFFFF, 16)
	d.put_bits((len ^ 0xFFFF) & 0xFFFF, 16)

	sent := 0
	for sent < len {
		if d.olen >= c_out_buf_size {
			d.out_flush()!
		}
		n := c_out_buf_size - d.olen
		if n > len - sent {
			n = len - sent
		}
		mem.memcpy(d.obuf + d.olen, d.win + (from + sent), isize(n))
		d.olen = d.olen + n
		sent = sent + n
	}
	return
}

fn (d &Deflater) flush_block(from int, len int, last bool) ! {
	if d.sym_n == 0 && len == 0 {
		if last {
			d.build_fixed()
			d.reserve(3 * c_put_bits_max_drain)!
			d.put_bits(1, 1)
			d.put_bits(1, 2)
			d.put_bits(int(d.lit.code[c_end_of_block]), int(d.lit.len[c_end_of_block]))
		}
		return
	}

	d.lit.n = c_num_lit_codes
	d.dist.n = c_num_dist_codes
	d.lit.freq[c_end_of_block] = d.lit.freq[c_end_of_block] + u32(1)

	d.lit.build(c_max_bits)
	d.dist.build(c_max_bits)
	lit_codes :: used_codes(d.lit, 257)
	dist_codes :: used_codes(d.dist, 1)
	d.scan_tree(lit_codes, dist_codes)
	d.clen.build(c_clen_max_bits)
	clen_codes := c_num_clen_codes
	for clen_codes > 4 && d.clen.len[int(c_clen_order[clen_codes - 1])] == u8(0) {
		clen_codes--
	}
	header_bits := u64(3 + 5 + 5 + 4) + u64(clen_codes) * u64(3)
	for i in 0..d.rle_n {
		s :: int(d.rle_sym[i])
		header_bits = header_bits + u64(d.clen.len[s]) + u64(clen_extra_bits(d.rle_sym[i]))
	}
	extra :: d.extra_bits()
	dyn_bits :: header_bits + d.lit.cost() + d.dist.cost() + extra

	fix_bits :: u64(3) + d.static_cost() + u64(0)

	store_bits := u64(0xFFFFFFFFFFFFFFF)
	if from >= 0 && len >= 0 && len <= 0xFFFF && from + len <= d.winlen {
		store_bits = u64(3) + u64(7) + u64(32) + u64(len) * u64(8)
	}

	if store_bits <= dyn_bits && store_bits <= fix_bits {
		d.send_stored(from, len, last)!
	} else if fix_bits <= dyn_bits {
		d.build_fixed()
		d.reserve(2 * c_put_bits_max_drain)!
		d.put_bits(if last { 1 } else { 0 }, 1)
		d.put_bits(1, 2)
		d.send_symbols()!
	} else {
		d.reserve(5 * c_put_bits_max_drain)!
		d.put_bits(if last { 1 } else { 0 }, 1)
		d.put_bits(2, 2)
		d.put_bits(lit_codes - 257, 5)
		d.put_bits(dist_codes - 1, 5)
		d.put_bits(clen_codes - 4, 4)
		for i in 0..clen_codes {
			d.reserve(c_put_bits_max_drain)!
			d.put_bits(int(d.clen.len[int(c_clen_order[i])]), 3)
		}
		for i in 0..d.rle_n {
			d.reserve(2 * c_put_bits_max_drain)!
			s :: int(d.rle_sym[i])
			d.put_bits(int(d.clen.code[s]), int(d.clen.len[s]))
			xb :: clen_extra_bits(d.rle_sym[i])
			if xb != 0 {
				d.put_bits(int(d.rle_ext[i]), xb)
			}
		}
		d.send_symbols()!
	}

	d.sym_n = 0
	d.lit.clear_freq(c_num_lit_codes)
	d.dist.clear_freq(c_num_dist_codes)
	if d.opts.on_progress != nil {
		ok :: d.opts.on_progress(Progress{
			op:          .add
			entry_index: d.index
			entry_count: d.count
			entry_name:  d.entry
			entry_done:  d.total_in
			entry_total: d.expected
			total_done:  d.total_in
			total_total: d.expected
		}, d.opts.user_data)
		if !ok {
			return error('zip: cancelled while compressing', code: c_err_cancelled)
		}
	}
	return
}

fn (d &Deflater) store_only() ! {
	for {
		d.fill_window()!
		avail :: d.winlen - d.strstart
		if avail == 0 {
			break
		}
		n := avail
		if n > 0xFFFF {
			n = 0xFFFF
		}
		d.strstart = d.strstart + n
		d.lookahead = d.winlen - d.strstart
		last :: d.src_at >= d.src_end && d.strstart >= d.winlen
		d.send_stored(d.strstart - n, n, last)!
		d.block_start = d.strstart
		if last {
			return
		}
	}
	d.send_stored(0, 0, true)!
	return
}

fn (d &Deflater) maybe_flush(full bool, upto int) ! {
	if !full {
		return
	}
	d.flush_block(d.block_start, upto - d.block_start, false)!
	d.block_start = upto
	return
}

fn (d &Deflater) prime_hash() {
	d.ins_h = 0
	d.update_hash(d.win[d.strstart])
	if d.lookahead > 1 {
		d.update_hash(d.win[d.strstart + 1])
	}
}

fn (d &Deflater) deflate_fast() ! {
	for {
		if d.lookahead < c_min_lookahead {
			d.fill_window()!
		}
		if d.lookahead == 0 {
			break
		}

		hash_head := 0
		if d.lookahead >= c_min_match {
			hash_head = d.insert_string(d.strstart)
		}
		d.match_length = c_min_match - 1
		if hash_head != 0 && d.strstart - hash_head <= c_window_size {
			d.match_length = d.longest_match(hash_head)
		}

		if d.match_length >= c_min_match {
			full :: d.record_match(d.strstart - d.match_start, d.match_length)
			d.lookahead = d.lookahead - d.match_length
			if d.match_length <= d.cfg_lazy && d.lookahead >= c_min_match {
				n := d.match_length - 1
				for n > 0 {
					d.strstart++
					d.insert_string(d.strstart)
					n--
				}
				d.strstart++
			} else {
				d.strstart = d.strstart + d.match_length
				d.prime_hash()
			}
			d.match_length = 0
			d.maybe_flush(full, d.strstart)!
			continue
		}

		full :: d.record_lit(d.win[d.strstart])
		d.lookahead--
		d.strstart++
		d.maybe_flush(full, d.strstart)!
	}
	return
}

fn (d &Deflater) deflate_slow() ! {
	for {
		if d.lookahead < c_min_lookahead {
			d.fill_window()!
		}
		if d.lookahead == 0 {
			break
		}

		hash_head := 0
		if d.lookahead >= c_min_match {
			hash_head = d.insert_string(d.strstart)
		}

		prev_length :: d.match_length
		prev_match :: d.match_start
		d.match_length = c_min_match - 1

		if hash_head != 0 && prev_length < d.cfg_lazy && d.strstart - hash_head <= c_window_size {
			d.match_length = d.longest_match(hash_head)
			if d.match_length < c_min_match {
				d.match_length = c_min_match - 1
			}
			if d.match_length == c_min_match && d.strstart - d.match_start > 4096 {
				d.match_length = c_min_match - 1
			}
		}

		if prev_length >= c_min_match && d.match_length <= prev_length {
			max_insert :: d.strstart + d.lookahead - c_min_match
			full :: d.record_match(d.strstart - 1 - prev_match, prev_length)
			d.lookahead = d.lookahead - (prev_length - 1)
			n := prev_length - 2
			for n > 0 {
				d.strstart++
				if d.strstart <= max_insert {
					d.insert_string(d.strstart)
				}
				n--
			}
			d.match_avail = false
			d.match_length = c_min_match - 1
			d.strstart++
			d.maybe_flush(full, d.strstart)!
			continue
		}

		if d.match_avail {
			full :: d.record_lit(d.win[d.strstart - 1])
			d.strstart++
			d.lookahead--
			d.maybe_flush(full, d.strstart - 1)!
			continue
		}

		d.match_avail = true
		d.strstart++
		d.lookahead--
	}
	if d.match_avail {
		d.record_lit(d.win[d.strstart - 1])
		d.match_avail = false
	}
	return
}

// run compresses input and terminates the stream.
pub fn (d &Deflater) run() ! {
	d.lit.clear_freq(c_num_lit_codes)
	d.dist.clear_freq(c_num_dist_codes)

	if d.level == 0 {
		d.store_only()!
		d.align()!
		d.out_flush()!
		return
	}

	d.fill_window()!
	if d.lookahead == 0 {
		d.flush_block(0, 0, true)!
		d.align()!
		d.out_flush()!
		return
	}
	d.prime_hash()

	if d.level <= c_fast_level_max {
		d.deflate_fast()!
	} else {
		d.deflate_slow()!
	}

	d.flush_block(d.block_start, d.strstart - d.block_start, true)!
	d.align()!
	d.out_flush()!
	return
}

// deflate_stream compresses `len` bytes at `at` of `src` into `dst`.
// deflate_stream returns the number of compressed bytes written.
pub fn deflate_stream(src &io.Reader, at u64, len u64, dst &io.Writer, opts Options) !u64 {
	d :: new_deflater(dst, opts)!
	defer {
		d.free()
	}
	d.reset(src, at, len)
	d.run()!
	return d.bytes_out()
}

// deflate_bytes compresses `b` into a raw DEFLATE stream.
// NOTE: returned array is allocated via `opts.allocator` and should be freed by the caller of this function
pub fn deflate_bytes(b []u8, opts Options) ![]u8 {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	src :: io.new_reader_from_bytes(b, alloc)!
	defer {
		src.free()
	}
	cap :: u64(b.len) + u64(b.len) / u64(2) + u64(1024)
	dst :: io.new_writer_to_memory(cap, alloc)!
	defer {
		dst.free()
	}
	deflate_stream(src, u64(0), u64(b.len), dst, opts)!
	return writer_take(dst, alloc)
}
