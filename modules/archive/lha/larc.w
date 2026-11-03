// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

c_lzs_magic :: 18

c_lz5_magic :: 19

c_lz5_prefill_runs :: 13

fn (d &Decoder) prefill_lz5() {
	p := d.out

	mem.memset(p, int(c_dict_fill), isize(d.dicsiz))
	at := c_lzs_magic
	for i in 0..256 {
		mem.memset(p + at, i, isize(c_lz5_prefill_runs))
		at = at + c_lz5_prefill_runs
	}
	for i in 0..256 {
		p[at + i] = u8(i)
	}
	at = at + 256
	for i in 0..256 {
		p[at + i] = u8(255 - i)
	}
	at = at + 256
	mem.memset(p + at, 0, isize(128))
	at = at + 128
	mem.memset(p + at, int(c_dict_fill), isize(d.dicsiz - at))
}

// next_byte returns the next raw byte of member, `0` if nothing left.
fn (d &Decoder) next_byte() !int {
	if d.inpos >= d.inlen {
		more :: d.fill_input()!
		if !more {
			return 0
		}
	}
	b :: int(d.inbuf[d.inpos])
	d.inpos++
	d.total_in = d.total_in + u64(1)
	return b
}

fn (d &Decoder) decode_c_lzs() !int {
	if d.read_bits(1)! != 0 {
		return d.read_bits(8)!
	}
	d.larc_matchpos = d.read_bits(11)!
	return d.read_bits(4)! + 0x100
}

@[inline]
fn (d &Decoder) decode_p_lzs() int {
	return (d.loc - d.larc_matchpos - c_lzs_magic) & (d.dicsiz - 1)
}

fn (d &Decoder) decode_c_lz5() !int {
	if d.larc_flagcnt == 0 {
		d.larc_flagcnt = 8
		d.larc_flag = d.next_byte()!
	}
	d.larc_flagcnt--
	c := d.next_byte()!
	if (d.larc_flag & 1) == 0 {
		d.larc_matchpos = c
		c = d.next_byte()!
		d.larc_matchpos = d.larc_matchpos + ((c & 0xF0) << 4)
		c = (c & 0x0F) + 0x100
	}
	d.larc_flag = d.larc_flag >> 1
	return c
}

@[inline]
fn (d &Decoder) decode_p_lz5() int {
	return (d.loc - d.larc_matchpos - c_lz5_magic) & (d.dicsiz - 1)
}
