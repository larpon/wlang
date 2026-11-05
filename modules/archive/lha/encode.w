// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import io

$import mem
$import hash.crc
$import compress.huffman

c_hash_bits :: 15

c_hash_size :: 1 << c_hash_bits

c_hash_mask :: c_hash_size - 1

c_hash_shift :: (c_hash_bits + c_threshold - 1) / c_threshold

c_min_lookahead :: c_maxmatch + c_threshold + 1

// c_sym_max how many symbols in one block (16 bit count)
c_sym_max :: 16384

c_out_buf_size :: 64 * 1024

// c_put_bits_max_drain max amount of bytes a single `put_bits` can push to output buffer
c_put_bits_max_drain :: 4

c_lvl_good :: [10]u16{0, 4, 4, 4, 4, 8, 8, 8, 32, 32}

c_lvl_lazy :: [10]u16{0, 4, 5, 6, 4, 16, 16, 32, 128, 256}

c_lvl_nice :: [10]u16{0, 8, 16, 32, 16, 32, 128, 128, 256, 256}

c_lvl_chain :: [10]u16{0, 4, 8, 32, 16, 32, 128, 256, 1024, 4096}

c_fast_level_max :: 3

// Encoder packs bytes into an `-lh4-`/`-lh5-`/`-lh6-`/`-lh7-` member.
pub struct Encoder {
	src          &io.Reader
	src_at       u64
	src_end      u64

	dst          &io.Writer

	bitbuf       u64 // buffer for pending bits (right aligned, oldest bit most significant)
	bitcnt       int
	obuf         &u8
	olen         int

	// Sliding "window"
	win          &u8
	wincap       int
	winlen       int // (valid) bytes in `win`
	strstart     int // current position matched
	lookahead    int // (valid) bytes at, or after, `strstart`
	ins_h        int
	wsize        int // method dictionary size
	wmask        int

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

	sym_c        &u16 // literal/length symbol of buffered step
	sym_p        &u16 // offset of buffered steps
	sym_n        int

	ct           &huffman.Enc // literal/length code
	tt           &huffman.Enc
	pt           &huffman.Enc // offset code

	method       Method
	np           int
	pbit         int
	max_match    int // longest match of the method (`-lh1-` stop at 60)

	// `-lh1-` code symbol tree
	dyn          &DynTree

	crc          u16
	total_in     u64
	total_out    u64
	expected     u64 // uncompressed total (for progress reporting)

	opts         Options
	entry        string
	index        int
	count        int
	allocator    mem.Allocator
}

// new_encoder retuns a new heap allocated `Encoder` ready to compress / write to `dst`.
pub fn new_encoder(dst &io.Writer, opts Options) !&Encoder {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	level := opts.level
	if level < 0 {
		level = 0
	}
	if level > 9 {
		level = 9
	}
	wincap :: 2 * c_max_dicsiz + c_maxmatch
	win :: &u8(alloc.alloc(u64(wincap)))
	head :: &u32(alloc.alloc(u64(c_hash_size) * u64(4)))
	prev :: &u16(alloc.alloc(u64(c_max_dicsiz) * u64(2)))
	obuf :: &u8(alloc.alloc(u64(c_out_buf_size)))
	sym_c :: &u16(alloc.alloc(u64(c_sym_max) * u64(2)))
	sym_p :: &u16(alloc.alloc(u64(c_sym_max) * u64(2)))
	if win == nil || head == nil || prev == nil || obuf == nil || sym_c == nil || sym_p == nil {
		return error('lha: could not allocate compression buffers', code: c_err_io)
	}
	ct :: huffman.new_enc(c_nc, has_single: true, allocator: alloc)!
	tt :: huffman.new_enc(c_nt, has_single: true, allocator: alloc)!
	pt :: huffman.new_enc(c_st0_np, has_single: true, allocator: alloc)!
	return &Encoder{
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
		ins_h:        0
		wsize:        0
		wmask:        0
		head:         head
		prev:         prev
		match_start:  0
		match_length: c_threshold - 1
		match_avail:  false
		level:        level
		cfg_good:     int(c_lvl_good[level])
		cfg_lazy:     int(c_lvl_lazy[level])
		cfg_nice:     int(c_lvl_nice[level])
		cfg_chain:    int(c_lvl_chain[level])
		sym_c:        sym_c
		sym_p:        sym_p
		sym_n:        0
		ct:           ct
		tt:           tt
		pt:           pt
		method:       .lh5
		np:           14
		pbit:         4
		max_match:    c_maxmatch
		dyn:          nil
		crc:          crc.crc16_begin()
		total_in:     u64(0)
		total_out:    u64(0)
		expected:     u64(0)
		opts:         opts
		entry:        ''
		index:        -1
		count:        0
		allocator:    alloc
		@allocator:   alloc
	}
}

// reset resets encoder compressor at `[at, at + len)` of `src`
pub fn (e &Encoder) reset(src &io.Reader, at u64, len u64, m Method) ! {
	if m == .lh4 || m == .lh5 {
		e.pbit = 4
		e.np = 14
	} else if m == .lh6 {
		e.pbit = 5
		e.np = 16
	} else if m == .lh7 {
		e.pbit = 5
		e.np = 17
	} else if m == .lh1 {
		e.pbit = 0
		e.np = c_np_lh1
	} else {
		return error('lha: unsupprted pack method: ${m.name()}'@error, code: c_err_unsupported)
	}
	e.method = m
	e.max_match = if m == .lh1 { c_dyn_maxmatch_lh1 } else { c_maxmatch }
	e.wsize = 1 << m.dicbit()
	e.wmask = e.wsize - 1
	e.wincap = 2 * e.wsize + c_maxmatch
	e.src = src
	e.src_at = at
	e.src_end = at + len
	e.expected = len
	e.bitbuf = u64(0)
	e.bitcnt = 0
	e.olen = 0
	e.winlen = 0
	e.strstart = 0
	e.lookahead = 0
	e.ins_h = 0
	e.match_start = 0
	e.match_length = c_threshold - 1
	e.match_avail = false
	e.sym_n = 0
	e.crc = crc.crc16_begin()
	e.total_in = u64(0)
	e.total_out = u64(0)
	mem.memset(e.head, 0, isize(c_hash_size) * isize(4))
	if m == .lh1 {
		if e.dyn == nil {
			e.dyn = new_dyn_tree(e.allocator)!
		}
		e.dyn.start_c(c_dyn_nmax_lh1, c_dyn_maxmatch_lh1)
		// Uses `shuff.w` tables
		e.pt.n = e.np
		prepared(e.pt.len, e.np, false)
		e.pt.single = -1
		e.pt.assign_codes()
	}
	return
}

pub fn (e &Encoder) label(name string, index int, count int) {
	e.entry = name
	e.index = index
	e.count = count
}

// crc16 returns the CRC-16 of input since last `reset`.
pub fn (e &Encoder) crc16() u16 {
	return crc.crc16_end(e.crc)
}

// bytes_in returns how many uncompressed bytes were processed since last `reset`.
pub fn (e &Encoder) bytes_in() u64 {
	return e.total_in
}

// bytes_out returns how many compressed bytes were produced since last `reset`.
pub fn (e &Encoder) bytes_out() u64 {
	return e.total_out
}

// free release the compressor's buffers and `e` itself.
pub fn (e &Encoder) free() {
	a :: e.allocator
	if e.win != nil {
		a.free(e.win)
		e.win = nil
	}
	if e.head != nil {
		a.free(e.head)
		e.head = nil
	}
	if e.prev != nil {
		a.free(e.prev)
		e.prev = nil
	}
	if e.obuf != nil {
		a.free(e.obuf)
		e.obuf = nil
	}
	if e.sym_c != nil {
		a.free(e.sym_c)
		e.sym_c = nil
	}
	if e.sym_p != nil {
		a.free(e.sym_p)
		e.sym_p = nil
	}
	if e.ct != nil {
		e.ct.free()
		e.ct = nil
	}
	if e.tt != nil {
		e.tt.free()
		e.tt = nil
	}
	if e.pt != nil {
		e.pt.free()
		e.pt = nil
	}
	if e.dyn != nil {
		e.dyn.free()
		e.dyn = nil
	}
	a.free(e)
}

fn (e &Encoder) out_flush() ! {
	if e.olen > 0 {
		e.dst.write(e.obuf, e.olen)!
		e.total_out = e.total_out + u64(e.olen)
		e.olen = 0
	}
	return
}

fn (e &Encoder) reserve(need int) ! {
	if e.olen + need > c_out_buf_size {
		e.out_flush()!
	}
	return
}

// put_bits appends low `n` bits of `v` to output (significant bit first).
// NOTE: caller must reserve enough space (See `reserve`)
fn (e &Encoder) put_bits(v int, n int) {
	if n == 0 {
		return
	}
	e.bitbuf = (e.bitbuf << u64(n)) | u64(v & ((1 << n) - 1))
	e.bitcnt = e.bitcnt + n
	for e.bitcnt >= 8 {
		e.obuf[e.olen] = u8((e.bitbuf >> u64(e.bitcnt - 8)) & u64(0xFF))
		e.olen++
		e.bitcnt = e.bitcnt - 8
	}
}

@[inline]
fn (e &Encoder) put_code(h &huffman.Enc, s int) {
	e.put_bits(int(h.code[s]), int(h.len[s]))
}

fn (e &Encoder) align() ! {
	if e.bitcnt > 0 {
		e.reserve(c_put_bits_max_drain)!
		e.put_bits(0, 8 - e.bitcnt)
	}
	return
}

@[inline]
fn (e &Encoder) update_hash(b u8) {
	e.ins_h = ((e.ins_h << c_hash_shift) ^ int(b)) & c_hash_mask
}

fn (e &Encoder) fill_window() ! {
	for {
		if e.lookahead >= c_min_lookahead {
			return
		}
		if e.src_at >= e.src_end {
			// No more input
			return
		}
		if e.wincap - e.winlen < c_maxmatch && e.strstart >= e.wsize {
			mem.memcpy(e.win, e.win + e.wsize, isize(e.winlen - e.wsize))
			e.winlen = e.winlen - e.wsize
			e.strstart = e.strstart - e.wsize
			e.match_start = e.match_start - e.wsize
			for i in 0..c_hash_size {
				h :: int(e.head[i])
				e.head[i] = if h >= e.wsize { u32(h - e.wsize) } else { u32(0) }
			}
			for i in 0..e.wsize {
				pv :: int(e.prev[i])
				e.prev[i] = if pv >= e.wsize { u16(pv - e.wsize) } else { u16(0) }
			}
		}
		want := e.wincap - e.winlen
		if want <= 0 {
			return
		}
		left :: e.src_end - e.src_at
		if u64(want) > left {
			want = int(left)
		}
		e.src.read_at(e.src_at, e.win + e.winlen, want)!
		e.crc = crc.crc16_update(e.crc, e.win + e.winlen, want)
		e.src_at = e.src_at + u64(want)
		e.total_in = e.total_in + u64(want)
		e.winlen = e.winlen + want
		e.lookahead = e.winlen - e.strstart
	}
	return
}

fn (e &Encoder) insert_string(pos int) int {
	e.update_hash(e.win[pos + c_threshold - 1])
	prev_head :: int(e.head[e.ins_h])
	e.prev[pos & e.wmask] = u16(prev_head)
	e.head[e.ins_h] = u32(pos)
	return prev_head
}

fn (e &Encoder) longest_match(cur int) int {
	scan :: e.strstart
	max_len := e.lookahead
	if max_len > e.max_match {
		max_len = e.max_match
	}
	if max_len < c_threshold {
		return 0
	}
	best := e.match_length
	if best < c_threshold - 1 {
		best = c_threshold - 1
	}
	if best >= max_len {
		return 0
	}
	chain := e.cfg_chain
	if best >= e.cfg_good {
		chain = chain >> 2
	}
	nice := e.cfg_nice
	if nice > max_len {
		nice = max_len
	}
	limit := 0
	if scan > e.wsize {
		limit = scan - e.wsize
	}
	m := cur
	found := 0
	for chain > 0 && m > limit {
		chain--
		if e.win[m + best] != e.win[scan + best] {
			m = int(e.prev[m & e.wmask])
			continue
		}
		l := 0
		for l < max_len && e.win[m + l] == e.win[scan + l] {
			l++
		}
		if l > best {
			best = l
			found = l
			e.match_start = m
			if l >= nice {
				break
			}
			if best >= max_len {
				break
			}
		}
		m = int(e.prev[m & e.wmask])
	}
	if found < c_threshold {
		return 0
	}
	return found
}

fn (e &Encoder) record_lit(b u8) bool {
	e.sym_c[e.sym_n] = u16(b)
	e.sym_p[e.sym_n] = u16(0)
	e.sym_n++
	e.ct.freq[int(b)] = e.ct.freq[int(b)] + u32(1)
	return e.sym_n >= c_sym_max
}

fn (e &Encoder) record_match(dist int, len int) bool {
	sym :: len + 256 - c_threshold
	off :: dist - 1
	e.sym_c[e.sym_n] = u16(sym)
	e.sym_p[e.sym_n] = u16(off)
	e.sym_n++
	e.ct.freq[sym] = e.ct.freq[sym] + u32(1)
	e.pt.freq[offset_code(off)] = e.pt.freq[offset_code(off)] + u32(1)
	return e.sym_n >= c_sym_max
}

fn offset_code(off int) int {
	c := 0
	q := off
	for q != 0 {
		q = q >> 1
		c++
	}
	return c
}

fn (e &Encoder) encode_p(off int) {
	c :: offset_code(off)
	e.put_code(e.pt, c)
	if c > 1 {
		e.put_bits(off, c - 1)
	}
}

fn (e &Encoder) count_t_freq() {
	e.tt.clear_freq(c_nt)
	n :: e.ct.used_codes(0)
	i := 0
	for i < n {
		k :: int(e.ct.len[i])
		i++
		if k == 0 {
			count := 1
			for i < n && e.ct.len[i] == u8(0) {
				i++
				count++
			}
			if count <= 2 {
				e.tt.freq[0] = e.tt.freq[0] + u32(count)
			} else if count <= 18 {
				e.tt.freq[1] = e.tt.freq[1] + u32(1)
			} else if count == 19 {
				e.tt.freq[0] = e.tt.freq[0] + u32(1)
				e.tt.freq[1] = e.tt.freq[1] + u32(1)
			} else {
				e.tt.freq[2] = e.tt.freq[2] + u32(1)
			}
		} else {
			e.tt.freq[k + 2] = e.tt.freq[k + 2] + u32(1)
		}
	}
}

fn (e &Encoder) write_pt_len(h &huffman.Enc, n int, nbit int, i_special int) ! {
	nn :: h.used_codes(0)
	e.reserve(c_put_bits_max_drain)!
	e.put_bits(nn, nbit)
	i := 0
	for i < nn {
		k :: int(h.len[i])
		i++
		e.reserve(2 * c_put_bits_max_drain)!
		if k <= 6 {
			e.put_bits(k, 3)
		} else {
			// 7 is `1110`, 8 is `11110`, ... one more `1` per length ending in a `0`
			e.put_bits((1 << (k - 3)) - 2, k - 3)
		}
		if i == i_special {
			for i < 6 && h.len[i] == u8(0) {
				i++
			}
			e.reserve(c_put_bits_max_drain)!
			e.put_bits(i - 3, 2)
		}
	}
	return
}

fn (e &Encoder) write_c_len() ! {
	n :: e.ct.used_codes(0)
	e.reserve(c_put_bits_max_drain)!
	e.put_bits(n, c_cbit)
	i := 0
	for i < n {
		k :: int(e.ct.len[i])
		i++
		e.reserve(3 * c_put_bits_max_drain)!
		if k != 0 {
			e.put_code(e.tt, k + 2)
			continue
		}
		count := 1
		for i < n && e.ct.len[i] == u8(0) {
			i++
			count++
		}
		if count <= 2 {
			for _ in 0..count {
				e.put_code(e.tt, 0)
			}
		} else if count <= 18 {
			e.put_code(e.tt, 1)
			e.put_bits(count - 3, 4)
		} else if count == 19 {
			e.put_code(e.tt, 0)
			e.put_code(e.tt, 1)
			e.put_bits(15, 4)
		} else {
			e.put_code(e.tt, 2)
			e.put_bits(count - 20, c_cbit)
		}
	}
	return
}

fn (e &Encoder) send_direct() ! {
	t :: e.dyn
	for i in 0..e.sym_n {
		e.reserve(c_dyn_max_bits)!
		c :: int(e.sym_c[i])
		bits :: t.code_of(c, c_dyn_root_c)!
		for k in 0..bits {
			e.put_bits(int(t.path[k]), 1)
		}
		t.update_c(c)
		if c >= 256 {
			off :: int(e.sym_p[i])
			j :: off >> 6
			e.put_code(e.pt, j)
			e.put_bits(off & 63, 6)
		}
	}
	e.sym_n = 0
	e.report()!
	return
}

fn (e &Encoder) report() ! {
	if e.opts.on_progress != nil {
		ok :: e.opts.on_progress(Progress{
			op:          .add
			entry_index: e.index
			entry_count: e.count
			entry_name:  e.entry
			entry_done:  e.total_in
			entry_total: e.expected
			total_done:  e.total_in
			total_total: e.expected
		}, e.opts.user_data)
		if !ok {
			return error('lha: compression was canceled', code: c_err_cancelled)
		}
	}
	return
}

fn (e &Encoder) send_block() ! {
	if e.method == .lh1 {
		e.send_direct()!
		return
	}
	e.ct.n = c_nc
	e.ct.build(huffman.c_max_code_bits)
	e.reserve(c_put_bits_max_drain)!
	e.put_bits(e.sym_n, 16)

	if e.ct.single < 0 {
		e.count_t_freq()
		e.tt.n = c_nt
		e.tt.build(huffman.c_max_code_bits)
		if e.tt.single < 0 {
			e.write_pt_len(e.tt, c_nt, c_tbit, 3)!
		} else {
			e.reserve(2 * c_put_bits_max_drain)!
			e.put_bits(0, c_tbit)
			e.put_bits(e.tt.single, c_tbit)
		}
		e.write_c_len()!
	} else {
		e.reserve(4 * c_put_bits_max_drain)!
		e.put_bits(0, c_tbit)
		e.put_bits(0, c_tbit)
		e.put_bits(0, c_cbit)
		e.put_bits(e.ct.single, c_cbit)
	}

	e.pt.n = e.np
	e.pt.build(huffman.c_max_code_bits)
	if e.pt.single < 0 {
		e.write_pt_len(e.pt, e.np, e.pbit, -1)!
	} else {
		e.reserve(2 * c_put_bits_max_drain)!
		e.put_bits(0, e.pbit)
		e.put_bits(e.pt.single, e.pbit)
	}

	for i in 0..e.sym_n {
		e.reserve(3 * c_put_bits_max_drain)!
		c :: int(e.sym_c[i])
		e.put_code(e.ct, c)
		if c >= 256 {
			e.encode_p(int(e.sym_p[i]))
		}
	}

	e.sym_n = 0
	e.ct.clear_freq(c_nc)
	e.pt.clear_freq(e.np)
	e.report()!
	return
}

fn (e &Encoder) maybe_send(full bool) ! {
	if full {
		e.send_block()!
	}
	return
}

fn (e &Encoder) prime_hash() {
	e.ins_h = 0
	e.update_hash(e.win[e.strstart])
	if e.lookahead > 1 {
		e.update_hash(e.win[e.strstart + 1])
	}
}

fn (e &Encoder) pack_fast() ! {
	for {
		if e.lookahead < c_min_lookahead {
			e.fill_window()!
		}
		if e.lookahead == 0 {
			break
		}

		hash_head := 0
		if e.lookahead >= c_threshold {
			hash_head = e.insert_string(e.strstart)
		}
		e.match_length = c_threshold - 1
		if hash_head != 0 && e.strstart - hash_head <= e.wsize {
			e.match_length = e.longest_match(hash_head)
		}

		if e.match_length >= c_threshold {
			full :: e.record_match(e.strstart - e.match_start, e.match_length)
			e.lookahead = e.lookahead - e.match_length
			if e.match_length <= e.cfg_lazy && e.lookahead >= c_threshold {
				n := e.match_length - 1
				for n > 0 {
					e.strstart++
					e.insert_string(e.strstart)
					n--
				}
				e.strstart++
			} else {
				e.strstart = e.strstart + e.match_length
				e.prime_hash()
			}
			e.match_length = 0
			e.maybe_send(full)!
			continue
		}

		full :: e.record_lit(e.win[e.strstart])
		e.lookahead--
		e.strstart++
		e.maybe_send(full)!
	}
	return
}

fn (e &Encoder) pack_slow() ! {
	for {
		if e.lookahead < c_min_lookahead {
			e.fill_window()!
		}
		if e.lookahead == 0 {
			break
		}

		hash_head := 0
		if e.lookahead >= c_threshold {
			hash_head = e.insert_string(e.strstart)
		}

		prev_length :: e.match_length
		prev_match :: e.match_start
		e.match_length = c_threshold - 1

		if hash_head != 0 && prev_length < e.cfg_lazy && e.strstart - hash_head <= e.wsize {
			e.match_length = e.longest_match(hash_head)
			if e.match_length < c_threshold {
				e.match_length = c_threshold - 1
			}
		}

		if prev_length >= c_threshold && e.match_length <= prev_length {
			max_insert :: e.strstart + e.lookahead - c_threshold
			full :: e.record_match(e.strstart - 1 - prev_match, prev_length)
			e.lookahead = e.lookahead - (prev_length - 1)
			n := prev_length - 2
			for n > 0 {
				e.strstart++
				if e.strstart <= max_insert {
					e.insert_string(e.strstart)
				}
				n--
			}
			e.match_avail = false
			e.match_length = c_threshold - 1
			e.strstart++
			e.maybe_send(full)!
			continue
		}

		if e.match_avail {
			full :: e.record_lit(e.win[e.strstart - 1])
			e.strstart++
			e.lookahead--
			e.maybe_send(full)!
			continue
		}

		e.match_avail = true
		e.strstart++
		e.lookahead--
	}
	if e.match_avail {
		e.record_lit(e.win[e.strstart - 1])
		e.match_avail = false
	}
	return
}

fn (e &Encoder) pack_literal() ! {
	for {
		e.fill_window()!
		if e.strstart >= e.winlen {
			break
		}
		full :: e.record_lit(e.win[e.strstart])
		e.strstart++
		e.lookahead = e.winlen - e.strstart
		e.maybe_send(full)!
	}
	return
}

// run encode/compress all of input and terminate the member.
pub fn (e &Encoder) run() ! {
	e.ct.clear_freq(c_nc)
	if e.method != .lh1 {
		// NOTE: it seems like `-lh1-`'s offset is a fixed table?
		e.pt.clear_freq(e.np)
	}
	e.tt.clear_freq(c_nt)

	e.fill_window()!
	if e.lookahead == 0 {
		// An empty member
		e.out_flush()!
		return
	}
	e.prime_hash()

	if e.level == 0 {
		e.pack_literal()!
	} else if e.level <= c_fast_level_max {
		e.pack_fast()!
	} else {
		e.pack_slow()!
	}

	if e.sym_n > 0 {
		e.send_block()!
	}
	e.align()!
	e.out_flush()!
	return
}

// encode_stream packs `len` bytes at `at` of `src` into `dst` with method `m`.
// encode_stream returns the number of compressed bytes written.
pub fn encode_stream(src &io.Reader, at u64, len u64, m Method, dst &io.Writer, opts Options) !u64 {
	e :: new_encoder(dst, opts)!
	defer {
		e.free()
	}
	e.reset(src, at, len, m)!
	e.run()!
	return e.bytes_out()
}

// encode_bytes packs `b` into a raw `m` coded stream.
// NOTE: returned array is allocated via `opts.allocator` and should be free'd by the caller of this function
pub fn encode_bytes(b []u8, m Method, opts Options) ![]u8 {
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
	encode_stream(src, u64(0), u64(b.len), m, dst, opts)!
	return writer_take(dst, alloc)
}
