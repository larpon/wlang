// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
c_st0_n1 :: 286

c_st0_extrabits :: 8

c_st0_lenfield :: 4

c_st0_np :: 8 * 1024 / 64

c_prepared_lh1 :: [6]int{3, 0x01, 0x04, 0x0C, 0x18, 0x30}

c_prepared_lh3 :: [8]int{2, 0x01, 0x01, 0x03, 0x06, 0x0D, 0x1F, 0x4E}

fn prepared(lens &u8, np int, lh3 bool) {
	j := if lh3 { c_prepared_lh3[0] } else { c_prepared_lh1[0] }
	steps := if lh3 { 7 } else { 5 }
	at := 1
	for i in 0..np {
		for at <= steps {
			step :: if lh3 { c_prepared_lh3[at] } else { c_prepared_lh1[at] }
			if step != i {
				break
			}
			j++
			at++
		}
		lens[i] = u8(j)
	}
}

c_np_lh1 :: 4 * 1024 / 64

fn (d &Decoder) read_tree_c() ! {
	i := 0
	for i < c_st0_n1 {
		if d.read_bits(1)! != 0 {
			d.lens[i] = u8(d.read_bits(c_st0_lenfield)! + 1)
		} else {
			d.lens[i] = u8(0)
		}
		i++
		if i == 3 && d.lens[0] == u8(1) && d.lens[1] == u8(1) && d.lens[2] == u8(1) {
			d.lit.set_single(d.read_bits(c_cbit)!)
			return
		}
	}
	d.lit.build(d.lens, c_st0_n1)!
	return
}

fn (d &Decoder) read_tree_p() !bool {
	i := 0
	for i < c_st0_np {
		d.lens[i] = u8(d.read_bits(c_st0_lenfield)!)
		i++
		if i == 3 && d.lens[0] == u8(1) && d.lens[1] == u8(1) && d.lens[2] == u8(1) {
			d.pos.set_single(d.read_bits(c_max_dicbit - 6)!)
			return true
		}
	}
	return false
}

// decode_c_st0 reads next literal/length symbol of a `-lh3-` stream.
fn (d &Decoder) decode_c_st0() !int {
	if d.blocksize == 0 {
		d.blocksize = d.read_bits(16)!
		if d.blocksize == 0 {
			return error('lha: compressed data has no symbols in block', code: c_err_bad_format)
		}
		d.read_tree_c()!
		single := false
		if d.read_bits(1)! != 0 {
			single = d.read_tree_p()!
		} else {
			prepared(d.lens, c_st0_np, true)
		}
		if !single {
			d.pos.build(d.lens, c_st0_np)!
		}
	}
	d.blocksize--
	j := d.decode_sym(d.lit)!
	if j == c_st0_n1 - 1 {
		j = j + d.read_bits(c_st0_extrabits)!
	}
	return j
}

// decode_p_st0 read next match offset of `-lh1-` or `-lh3-` stream.
fn (d &Decoder) decode_p_st0() !int {
	j :: d.decode_sym(d.pos)!
	if j < 0 || j >= d.np {
		return error('lha: offset code ${j} is out of range for a ${d.np} code table'@error, code: c_err_bad_format)
	}
	return (j << 6) + d.read_bits(6)!
}
