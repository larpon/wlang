// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import io

$import mem
$import hash.crc
$import compress.huffman

c_dict_fill :: u8(0x20)

pub struct Decoder {
	src           &io.Reader
	src_at        u64
	src_end       u64 // never read at, or past, this

	inbuf         &u8
	incap         int
	inlen         int // (valid) bytes in `inbuf`
	inpos         int // next byte of `inbuf`

	bitbuf        u64
	bitcnt        int

	out           &u8 // `dicsiz` bytes of history
	outcap        int
	wpos          int // bytes currently in `out`
	flushed       int // bytes of `out` flushed to writer

	dst           &io.Writer

	lit           &huffman.Decode // literal/length tree
	pos           &huffman.Decode // code length tree
	lens          &u8

	method        Method
	dicbit        int
	dicsiz        int
	np            int // number of offset codes
	pbit          int
	adjust        int
	min_match     int
	max_match     int
	blocksize     int // symbols left in the current block
	loc           int
	produced      u64 // bytes decoded so far

	// adaptive Huffman tree (`-lh1-` and `-lh2-` (dhuff.w))
	dyn           &DynTree

	// LArc state (`-lzs-` and `-lz5-` (larc.w))
	larc_flag     int
	larc_flagcnt  int
	larc_matchpos int

	crc           u16
	total_in      u64 // compressed bytes processed
	total_out     u64 // uncompressed bytes produced
	expected      u64 // the member's original size (determines end of stream)
	done          bool

	opts          Options
	entry         string
	index         int
	count         int
	allocator     mem.Allocator
}

// new_decoder returns a `Decoder` (decompressor) reading from `src` and writing to `dst`.
pub fn new_decoder(src &io.Reader, dst &io.Writer, opts Options) !&Decoder {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	chunk :: opts.effective_chunk_size()
	outcap :: c_max_dicsiz + chunk + c_maxmatch
	inbuf := &u8(alloc.alloc(u64(chunk)))
	out := &u8(alloc.alloc(u64(outcap)))
	lens := &u8(alloc.alloc(u64(c_nc)))
	if inbuf == nil || out == nil || lens == nil {
		if inbuf != nil {
			alloc.free(inbuf)
		}
		if out != nil {
			alloc.free(out)
		}
		if lens != nil {
			alloc.free(lens)
		}
		return error('lha: can not allocate the decompression buffers', code: c_err_io)
	}
	lit :: huffman.new_decode(c_nc, c_fast_bits, false, alloc)!
	pos :: huffman.new_decode(c_nc, c_fast_bits, false, alloc)!
	return &Decoder{
		src:           src
		src_at:        u64(0)
		src_end:       u64(0)
		inbuf:         inbuf
		incap:         chunk
		inlen:         0
		inpos:         0
		bitbuf:        u64(0)
		bitcnt:        0
		out:           out
		outcap:        outcap
		wpos:          0
		flushed:       0
		dst:           dst
		lit:           lit
		pos:           pos
		lens:          lens
		method:        .lh5
		dicbit:        0
		dicsiz:        0
		np:            0
		pbit:          0
		adjust:        256 - c_threshold
		min_match:     c_threshold
		max_match:     c_maxmatch
		blocksize:     0
		loc:           0
		produced:      u64(0)
		dyn:           nil
		larc_flag:     0
		larc_flagcnt:  0
		larc_matchpos: 0
		crc:           crc.crc16_begin()
		total_in:      u64(0)
		total_out:     u64(0)
		expected:      u64(0)
		done:          false
		opts:          opts
		entry:         ''
		index:         -1
		count:         0
		allocator:     alloc
		@allocator:    alloc
	}
}

// reset resets the decompressor at member of `m` spanning `[at, at + packed)`, `orig` bytes.
pub fn (d &Decoder) reset(at u64, packed u64, orig u64, m Method) ! {
	if m == .lh4 || m == .lh5 {
		d.pbit = 4
		d.np = 14
	} else if m == .lh6 {
		d.pbit = 5
		d.np = 16
	} else if m == .lh7 {
		d.pbit = 5
		d.np = 17
	} else if m == .lh1 {
		// One offset code per 64 bytes of its 4 KiB dictionary??
		d.np = c_np_lh1
		d.pbit = 0
	} else if m == .lh2 || m == .lzs || m == .lz5 {
		d.np = 0
		d.pbit = 0
	} else if m == .lh3 {
		d.np = c_st0_np
		d.pbit = 0
	} else {
		return error('lha: ${m.name()} is not a method this module can unpack'@error, code: c_err_unsupported)
	}
	d.method = m
	d.dicbit = m.dicbit()
	d.dicsiz = 1 << d.dicbit
	// LArc's `-lzs-` names matches from two bytes and up. All other method from three??
	d.adjust = if m == .lzs { 256 - 2 } else { 256 - c_threshold }
	d.min_match = if m == .lzs { 2 } else { c_threshold }
	d.max_match = if m == .lh1 { c_dyn_maxmatch_lh1 } else { c_maxmatch }
	d.src_at = at
	d.src_end = at + packed
	d.inlen = 0
	d.inpos = 0
	d.bitbuf = u64(0)
	d.bitcnt = 0
	d.blocksize = 0
	d.loc = 0
	d.produced = u64(0)
	d.larc_flag = 0
	d.larc_flagcnt = 0
	d.larc_matchpos = 0
	d.crc = crc.crc16_begin()
	d.total_in = u64(0)
	d.total_out = u64(0)
	d.expected = orig
	d.done = false
	if m == .lz5 {
		d.prefill_lz5()
	} else {
		mem.memset(d.out, int(c_dict_fill), isize(d.dicsiz))
	}
	d.wpos = d.dicsiz
	d.flushed = d.dicsiz
	if m == .lh1 || m == .lh2 {
		if d.dyn == nil {
			d.dyn = new_dyn_tree(d.allocator)!
		}
		if m == .lh1 {
			d.dyn.start_c(c_dyn_nmax_lh1, c_dyn_maxmatch_lh1)
		} else {
			d.dyn.start_c(c_dyn_nmax_lh2, c_maxmatch)
			d.dyn.start_p(d.dicbit)
		}
	}
	if m == .lh1 {
		prepared(d.lens, d.np, false)
		d.pos.build(d.lens, d.np)!
	}
	return
}

// label labels this decoding stream for the progress report.
pub fn (d &Decoder) label(name string, index int, count int) {
	d.entry = name
	d.index = index
	d.count = count
}

pub fn (d &Decoder) retarget(dst &io.Writer) {
	d.dst = dst
}

// crc16 returns the CRC-16 of everything decompressed since last `reset`.
pub fn (d &Decoder) crc16() u16 {
	return crc.crc16_end(d.crc)
}

// bytes_in returns how many compressed bytes processed since last `reset`.
pub fn (d &Decoder) bytes_in() u64 {
	return d.total_in
}

// bytes_out returns how many uncompressed bytes produced since last `reset`.
pub fn (d &Decoder) bytes_out() u64 {
	return d.total_out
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
	if d.lens != nil {
		a.free(d.lens)
		d.lens = nil
	}
	if d.lit != nil {
		d.lit.free()
		d.lit = nil
	}
	if d.pos != nil {
		d.pos.free()
		d.pos = nil
	}
	if d.dyn != nil {
		d.dyn.free()
		d.dyn = nil
	}
	a.free(d)
}

// fill_input reads in the next chunk of compressed input.
// fill_input returns `false` if at the end of the member.
fn (d &Decoder) fill_input() !bool {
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

fn (d &Decoder) refill() ! {
	for d.bitcnt <= 56 {
		if d.inpos >= d.inlen {
			more :: d.fill_input()!
			if !more {
				// LHa feeds zero bytes past the end of member?
				d.bitcnt = 64
				return
			}
		}
		d.bitbuf = d.bitbuf | (u64(d.inbuf[d.inpos]) << u64(56 - d.bitcnt))
		d.inpos++
		d.bitcnt = d.bitcnt + 8
		d.total_in = d.total_in + u64(1)
	}
	return
}

fn (d &Decoder) peek_bits(n int) int {
	if n == 0 {
		return 0
	}
	return int(d.bitbuf >> u64(64 - n))
}

@[inline]
fn (d &Decoder) skip_bits(n int) {
	d.bitbuf = d.bitbuf << u64(n)
	d.bitcnt = d.bitcnt - n
}

fn (d &Decoder) ensure_bits(n int) ! {
	if d.bitcnt < n {
		d.refill()!
	}
	return
}

// read_bits returns the next `n` bits (`n` up to 16) with most significant bit first.
fn (d &Decoder) read_bits(n int) !int {
	if n == 0 {
		return 0
	}
	d.ensure_bits(n)!
	v :: d.peek_bits(n)
	d.skip_bits(n)
	return v
}

fn (d &Decoder) decode_sym(h &huffman.Decode) !int {
	if h.single >= 0 {
		return h.single
	}
	d.ensure_bits(huffman.c_max_code_bits)!
	e :: h.fast[d.peek_bits(h.fast_bits)]
	if e != u16(0) {
		d.skip_bits(int(e) >> h.fast_bits)
		return int(e & h.fast_mask)
	}

	code := 0
	first := 0
	index := 0
	for l in 1..huffman.c_max_code_bits + 1 {
		code = code | d.peek_bits(1)
		d.skip_bits(1)
		cnt :: int(h.count[l])
		if code - first < cnt {
			return int(h.symbol[index + (code - first)])
		}
		index = index + cnt
		first = (first + cnt) << 1
		code = code << 1
	}
	return error('lha: invalid Huffman code in compressed data', code: c_err_bad_format)
}

// read_pt_len reads, at most, `nn` code lengths into "pt"
//
// `i_special` index does splicing (`-1` = no splice)
fn (d &Decoder) read_pt_len(nn int, nbit int, i_special int) ! {
	n :: d.read_bits(nbit)!
	if n == 0 {
		d.pos.set_single(d.read_bits(nbit)!)
		return
	}
	if n > nn {
		return error('lha: a block declares ${n} code lengths where at most ${nn} fit'@error, code: c_err_bad_format)
	}
	i := 0
	for i < n {
		c := d.read_bits(3)!
		if c == 7 {
			// 7 is `1110`, 8 is `11110`, ... one more `1` per length + einding `0`
			d.ensure_bits(1)!
			for d.peek_bits(1) == 1 {
				d.skip_bits(1)
				c++
				if c > huffman.c_max_code_bits {
					return error('lha: code length run past ${huffman.c_max_code_bits} bits'@error, code: c_err_bad_format)
				}
				d.ensure_bits(1)!
			}
			d.skip_bits(1)
		}
		d.lens[i] = u8(c)
		i++
		if i == i_special {
			z := d.read_bits(2)!
			for z > 0 && i < nn {
				d.lens[i] = u8(0)
				i++
				z--
			}
		}
	}
	for i < nn {
		d.lens[i] = u8(0)
		i++
	}
	d.pos.build(d.lens, nn)!
	return
}

fn (d &Decoder) read_c_len() ! {
	n :: d.read_bits(c_cbit)!
	if n == 0 {
		d.lit.set_single(d.read_bits(c_cbit)!)
		return
	}
	if n > c_nc {
		return error('lha: block declares ${n} codes, but only ${c_nc} fit'@error, code: c_err_bad_format)
	}
	i := 0
	for i < n {
		c :: d.decode_sym(d.pos)!
		if c <= 2 {
			run := 1
			if c == 1 {
				run = d.read_bits(4)! + 3
			} else if c == 2 {
				run = d.read_bits(c_cbit)! + 20
			}
			for run > 0 && i < c_nc {
				d.lens[i] = u8(0)
				i++
				run--
			}
		} else {
			d.lens[i] = u8(c - 2)
			i++
		}
	}
	for i < c_nc {
		d.lens[i] = u8(0)
		i++
	}
	d.lit.build(d.lens, c_nc)!
	return
}

fn (d &Decoder) decode_c_st1() !int {
	if d.blocksize == 0 {
		d.blocksize = d.read_bits(16)!
		if d.blocksize == 0 {
			return error('lha: compressed data contains block with 0 symbols', code: c_err_bad_format)
		}
		d.read_pt_len(c_nt, c_tbit, 3)!
		d.read_c_len()!
		d.read_pt_len(d.np, d.pbit, -1)!
	}
	d.blocksize--
	return d.decode_sym(d.lit)!
}

fn (d &Decoder) decode_p_st1() !int {
	j :: d.decode_sym(d.pos)!
	if j == 0 {
		return 0
	}
	if j > c_max_dicbit {
		return error('lha: offset code ${j} is > format limit'@error, code: c_err_bad_format)
	}
	return (1 << (j - 1)) + d.read_bits(j - 1)!
}

fn (d &Decoder) decode_c() !int {
	m :: d.method
	if m == .lh1 || m == .lh2 {
		return d.decode_c_dyn()!
	}
	if m == .lh3 {
		return d.decode_c_st0()!
	}
	if m == .lzs {
		return d.decode_c_lzs()!
	}
	if m == .lz5 {
		return d.decode_c_lz5()!
	}
	return d.decode_c_st1()!
}

fn (d &Decoder) decode_p() !int {
	m :: d.method
	if m == .lh1 || m == .lh3 {
		return d.decode_p_st0()!
	}
	if m == .lh2 {
		return d.decode_p_dyn()!
	}
	if m == .lzs {
		return d.decode_p_lzs()
	}
	if m == .lz5 {
		return d.decode_p_lz5()
	}
	return d.decode_p_st1()!
}

// flush_window hands everything decoded since the last `flush_window()` to the writer and forward the "window".
fn (d &Decoder) flush_window(slide bool) ! {
	n :: d.wpos - d.flushed
	if n > 0 {
		d.crc = crc.crc16_update(d.crc, d.out + d.flushed, n)
		if d.dst != nil {
			d.dst.write(d.out + d.flushed, n)!
		}
		d.total_out = d.total_out + u64(n)
		d.flushed = d.wpos
	}
	if slide && d.wpos > d.dicsiz {
		keep :: d.dicsiz
		mem.memcpy(d.out, d.out + (d.wpos - keep), isize(keep))
		d.wpos = keep
		d.flushed = keep
	}
	if d.opts.on_progress != nil && n > 0 {
		ok :: d.opts.on_progress(Progress{
			op:          .extract
			entry_index: d.index
			entry_count: d.count
			entry_name:  d.entry
			entry_done:  d.total_out
			entry_total: d.expected
			total_done:  d.total_out
			total_total: d.expected
		}, d.opts.user_data)
		if !ok {
			return error('lha: cancel durin decompression', code: c_err_cancelled)
		}
	}
	return
}

fn (d &Decoder) ensure_window_space(n int) ! {
	if d.wpos + n <= d.outcap {
		return
	}
	d.flush_window(true)!
	if d.wpos + n > d.outcap {
		return error('lha: decompression window overflow (${n} bytes needed)'@error, code: c_err_generic)
	}
	return
}

// run decompress one member.
pub fn (d &Decoder) run() ! {
	if d.dicsiz == 0 {
		return error('lha: decoder does not point at any member', code: c_err_generic)
	}
	mask :: d.dicsiz - 1
	for d.produced < d.expected {
		c :: d.decode_c()!
		if c < 256 {
			d.ensure_window_space(1)!
			d.out[d.wpos] = u8(c)
			d.wpos++
			d.produced = d.produced + u64(1)
			d.loc = (d.loc + 1) & mask
			continue
		}
		len := c - d.adjust
		if len < d.min_match || len > d.max_match {
			return error('lha: length symbol ${c} is out of range'@error, code: c_err_bad_format)
		}
		dist :: d.decode_p()! + 1
		if dist > d.dicsiz {
			return error('lha: distance ${dist} is longer than ${d.dicsiz} dictionary'@error, code: c_err_bad_format)
		}
		left :: d.expected - d.produced
		if u64(len) > left {
			len = int(left)
		}
		d.ensure_window_space(len)!
		from :: d.wpos - dist
		if dist >= len {
			mem.memcpy(d.out + d.wpos, d.out + from, isize(len))
		} else {
			for k in 0..len {
				d.out[d.wpos + k] = d.out[from + k]
			}
		}
		d.wpos = d.wpos + len
		d.produced = d.produced + u64(len)
		d.loc = (d.loc + len) & mask
	}
	d.flush_window(false)!
	d.done = true
	return
}

// decode_stream unpacks the `packed` byte member at `at` in `src` into `dst`.
// decode_stream returns the number of uncompressed bytes produced.
pub fn decode_stream(src &io.Reader, at u64, packed u64, orig u64, m Method, dst &io.Writer, opts Options) !u64 {
	d :: new_decoder(src, dst, opts)!
	defer {
		d.free()
	}
	d.reset(at, packed, orig, m)!
	d.run()!
	return d.bytes_out()
}

// decode_bytes unpacks raw `m` coded stream `b`, `orig` bytes long.
// NOTE: returned array is allocated via `opts.allocator` (caller is responsible for freeing)
pub fn decode_bytes(b []u8, orig u64, m Method, opts Options) ![]u8 {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	src :: io.new_reader_from_bytes(b, alloc)!
	defer {
		src.free()
	}
	dst :: io.new_writer_to_memory(orig, alloc)!
	defer {
		dst.free()
	}
	decode_stream(src, u64(0), u64(b.len), orig, m, dst, opts)!
	return writer_take(dst, alloc)
}

fn writer_take(s &io.Writer, a mem.Allocator) []u8 {
	n :: int(s.size())
	out := []u8{len: n, @allocator: a}
	if n > 0 {
		mem.memcpy(out.data, s.data(), isize(n))
	}
	return out
}
