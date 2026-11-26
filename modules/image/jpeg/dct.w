// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Accurate integer DCT of the IJG libjpeg (`jidctint.c`/`jfdctint.c`), 13 bit fixed point constants.
c_dct_const_bits :: 13
c_fix_0_298631336 :: 2446
c_fix_0_390180644 :: 3196
c_fix_0_541196100 :: 4433
c_fix_0_765366865 :: 6270
c_fix_0_899976223 :: 7373
c_fix_1_175875602 :: 9633
c_fix_1_501321110 :: 12299
c_fix_1_847759065 :: 15137
c_fix_1_961570560 :: 16069
c_fix_2_053119869 :: 16819
c_fix_2_562915447 :: 20995
c_fix_3_072711026 :: 25172

struct IdctOutput {
	plane     []u8
	at        int // index of the top left sample in `plane`
	stride    int
	precision int // 8 or 12
}

// range_limit returns IDCT output `value` plus `center`, limited to 0 .. `max`, like the libjpeg range limit table.
@[inline]
fn range_limit(value int, center int, max int) int {
	// libjpeg wraps the value around a table of 4 * (`max` + 1) entries
	wrapped := value & (max * 4 + 3)
	if wrapped > max * 2 + 1 {
		wrapped -= max * 4 + 4
	}
	sample := wrapped + center
	if sample < 0 {
		return 0
	}
	if sample > max {
		return max
	}
	return sample
}

fn idct_block(coefs []i16, base int, quant &Quant, ws &Workspace, out &IdctOutput) {
	pass1_bits := if out.precision == 8 { 2 } else { 1 }
	center := if out.precision == 8 { 128 } else { 2048 }
	max := if out.precision == 8 { 255 } else { 4095 }
	// the first pass transforms the columns of `coefs` to `ws`
	for col in 0..8 {
		src := base + col
		if coefs[src + 8] == 0 && coefs[src + 16] == 0 && coefs[src + 24] == 0 && coefs[src + 32] == 0 && coefs[src + 40] == 0
			&& coefs[src + 48] == 0 && coefs[src + 56] == 0 {
			dc := (int(coefs[src]) * quant.values[col]) << pass1_bits
			for row in 0..8 {
				ws.values[row * 8 + col] = dc
			}
			continue
		}
		// even part
		z2 := int(coefs[src + 16]) * quant.values[col + 16]
		z3 := int(coefs[src + 48]) * quant.values[col + 48]
		z1 := (z2 + z3) * c_fix_0_541196100
		tmp2 := z1 - z3 * c_fix_1_847759065
		tmp3 := z1 + z2 * c_fix_0_765366865
		z2 = int(coefs[src]) * quant.values[col]
		z3 = int(coefs[src + 32]) * quant.values[col + 32]
		tmp0 := (z2 + z3) << c_dct_const_bits
		tmp1 := (z2 - z3) << c_dct_const_bits
		tmp10 := tmp0 + tmp3
		tmp13 := tmp0 - tmp3
		tmp11 := tmp1 + tmp2
		tmp12 := tmp1 - tmp2
		// odd part
		tmp0 = int(coefs[src + 56]) * quant.values[col + 56]
		tmp1 = int(coefs[src + 40]) * quant.values[col + 40]
		tmp2 = int(coefs[src + 24]) * quant.values[col + 24]
		tmp3 = int(coefs[src + 8]) * quant.values[col + 8]
		odd := idct_odd(tmp0, tmp1, tmp2, tmp3)
		shift := c_dct_const_bits - pass1_bits
		round := 1 << (shift - 1)
		ws.values[col] = (tmp10 + odd.b3 + round) >> shift
		ws.values[col + 56] = (tmp10 - odd.b3 + round) >> shift
		ws.values[col + 8] = (tmp11 + odd.b2 + round) >> shift
		ws.values[col + 48] = (tmp11 - odd.b2 + round) >> shift
		ws.values[col + 16] = (tmp12 + odd.b1 + round) >> shift
		ws.values[col + 40] = (tmp12 - odd.b1 + round) >> shift
		ws.values[col + 24] = (tmp13 + odd.b0 + round) >> shift
		ws.values[col + 32] = (tmp13 - odd.b0 + round) >> shift
	}
	// the second pass transforms the rows of `ws` to samples
	shift := c_dct_const_bits + pass1_bits + 3
	round := 1 << (shift - 1)
	is_8bit := out.precision == 8
	for row in 0..8 {
		w := row * 8
		at := out.at + row * out.stride
		if ws.values[w + 1] == 0 && ws.values[w + 2] == 0 && ws.values[w + 3] == 0 && ws.values[w + 4] == 0
			&& ws.values[w + 5] == 0 && ws.values[w + 6] == 0 && ws.values[w + 7] == 0 {
			dc_shift := pass1_bits + 3
			sample := range_limit((ws.values[w] + (1 << (dc_shift - 1))) >> dc_shift, center, max)
			value := if is_8bit { u8(sample) } else { scale_12bit(sample) }
			for i in 0..8 {
				out.plane[at + i] = value
			}
			continue
		}
		// even part
		z2 := ws.values[w + 2]
		z3 := ws.values[w + 6]
		z1 := (z2 + z3) * c_fix_0_541196100
		tmp2 := z1 - z3 * c_fix_1_847759065
		tmp3 := z1 + z2 * c_fix_0_765366865
		tmp0 := (ws.values[w] + ws.values[w + 4]) << c_dct_const_bits
		tmp1 := (ws.values[w] - ws.values[w + 4]) << c_dct_const_bits
		tmp10 := tmp0 + tmp3
		tmp13 := tmp0 - tmp3
		tmp11 := tmp1 + tmp2
		tmp12 := tmp1 - tmp2
		odd := idct_odd(ws.values[w + 7], ws.values[w + 5], ws.values[w + 3], ws.values[w + 1])
		samples := [8]int{}
		samples[0] = tmp10 + odd.b3
		samples[7] = tmp10 - odd.b3
		samples[1] = tmp11 + odd.b2
		samples[6] = tmp11 - odd.b2
		samples[2] = tmp12 + odd.b1
		samples[5] = tmp12 - odd.b1
		samples[3] = tmp13 + odd.b0
		samples[4] = tmp13 - odd.b0
		for i in 0..8 {
			sample := range_limit((samples[i] + round) >> shift, center, max)
			out.plane[at + i] = if is_8bit { u8(sample) } else { scale_12bit(sample) }
		}
	}
}

struct OddPart {
	b0 int
	b1 int
	b2 int
	b3 int
}

// idct_odd returns the odd part of the 1D IDCT of inputs 7, 5, 3 and 1.
@[inline]
fn idct_odd(in7 int, in5 int, in3 int, in1 int) OddPart {
	z1 := in7 + in1
	z2 := in5 + in3
	z3 := in7 + in3
	z4 := in5 + in1
	z5 := (z3 + z4) * c_fix_1_175875602
	tmp0 := in7 * c_fix_0_298631336
	tmp1 := in5 * c_fix_2_053119869
	tmp2 := in3 * c_fix_3_072711026
	tmp3 := in1 * c_fix_1_501321110
	z1 = -z1 * c_fix_0_899976223
	z2 = -z2 * c_fix_2_562915447
	z3 = -z3 * c_fix_1_961570560 + z5
	z4 = -z4 * c_fix_0_390180644 + z5
	return OddPart{
		b0: tmp0 + z1 + z3
		b1: tmp1 + z2 + z4
		b2: tmp2 + z2 + z3
		b3: tmp3 + z1 + z4
	}
}

// scale_12bit returns 12 bit sample `sample` scaled to 8 bits.
@[inline]
fn scale_12bit(sample int) u8 {
	return u8((sample * 255 + 2047) / 4095)
}

struct Quant {
	values [64]int
}

struct Workspace {
	values [64]int
}

// fdct_block transforms the 64 centered samples of `ws` to DCT coefficients scaled up by 8, in place.
fn fdct_block(ws &Workspace) {
	pass1_bits :: 2
	// the first pass transforms the rows
	for row in 0..8 {
		w := row * 8
		tmp0 := ws.values[w] + ws.values[w + 7]
		tmp7 := ws.values[w] - ws.values[w + 7]
		tmp1 := ws.values[w + 1] + ws.values[w + 6]
		tmp6 := ws.values[w + 1] - ws.values[w + 6]
		tmp2 := ws.values[w + 2] + ws.values[w + 5]
		tmp5 := ws.values[w + 2] - ws.values[w + 5]
		tmp3 := ws.values[w + 3] + ws.values[w + 4]
		tmp4 := ws.values[w + 3] - ws.values[w + 4]
		tmp10 := tmp0 + tmp3
		tmp13 := tmp0 - tmp3
		tmp11 := tmp1 + tmp2
		tmp12 := tmp1 - tmp2
		shift :: c_dct_const_bits - pass1_bits
		round :: 1 << (shift - 1)
		ws.values[w] = (tmp10 + tmp11) << pass1_bits
		ws.values[w + 4] = (tmp10 - tmp11) << pass1_bits
		z1 := (tmp12 + tmp13) * c_fix_0_541196100
		ws.values[w + 2] = (z1 + tmp13 * c_fix_0_765366865 + round) >> shift
		ws.values[w + 6] = (z1 - tmp12 * c_fix_1_847759065 + round) >> shift
		odd := fdct_odd(tmp4, tmp5, tmp6, tmp7)
		ws.values[w + 7] = (odd.b0 + round) >> shift
		ws.values[w + 5] = (odd.b1 + round) >> shift
		ws.values[w + 3] = (odd.b2 + round) >> shift
		ws.values[w + 1] = (odd.b3 + round) >> shift
	}
	// the second pass transforms the columns
	for col in 0..8 {
		tmp0 := ws.values[col] + ws.values[col + 56]
		tmp7 := ws.values[col] - ws.values[col + 56]
		tmp1 := ws.values[col + 8] + ws.values[col + 48]
		tmp6 := ws.values[col + 8] - ws.values[col + 48]
		tmp2 := ws.values[col + 16] + ws.values[col + 40]
		tmp5 := ws.values[col + 16] - ws.values[col + 40]
		tmp3 := ws.values[col + 24] + ws.values[col + 32]
		tmp4 := ws.values[col + 24] - ws.values[col + 32]
		tmp10 := tmp0 + tmp3
		tmp13 := tmp0 - tmp3
		tmp11 := tmp1 + tmp2
		tmp12 := tmp1 - tmp2
		shift :: c_dct_const_bits + pass1_bits
		round :: 1 << (shift - 1)
		dc_round :: 1 << (pass1_bits - 1)
		ws.values[col] = (tmp10 + tmp11 + dc_round) >> pass1_bits
		ws.values[col + 32] = (tmp10 - tmp11 + dc_round) >> pass1_bits
		z1 := (tmp12 + tmp13) * c_fix_0_541196100
		ws.values[col + 16] = (z1 + tmp13 * c_fix_0_765366865 + round) >> shift
		ws.values[col + 48] = (z1 - tmp12 * c_fix_1_847759065 + round) >> shift
		odd := fdct_odd(tmp4, tmp5, tmp6, tmp7)
		ws.values[col + 56] = (odd.b0 + round) >> shift
		ws.values[col + 40] = (odd.b1 + round) >> shift
		ws.values[col + 24] = (odd.b2 + round) >> shift
		ws.values[col + 8] = (odd.b3 + round) >> shift
	}
}

// fdct_odd returns the odd part of the 1D forward DCT, outputs 7, 5, 3 and 1.
@[inline]
fn fdct_odd(tmp4 int, tmp5 int, tmp6 int, tmp7 int) OddPart {
	z1 := tmp4 + tmp7
	z2 := tmp5 + tmp6
	z3 := tmp4 + tmp6
	z4 := tmp5 + tmp7
	z5 := (z3 + z4) * c_fix_1_175875602
	z1 = -z1 * c_fix_0_899976223
	z2 = -z2 * c_fix_2_562915447
	z3 = -z3 * c_fix_1_961570560 + z5
	z4 = -z4 * c_fix_0_390180644 + z5
	return OddPart{
		b0: tmp4 * c_fix_0_298631336 + z1 + z3
		b1: tmp5 * c_fix_2_053119869 + z2 + z4
		b2: tmp6 * c_fix_3_072711026 + z2 + z3
		b3: tmp7 * c_fix_1_501321110 + z1 + z4
	}
}
