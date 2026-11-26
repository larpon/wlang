// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

c_arith_fixed_index :: 113 // probability estimation state of the fixed 0.5 probability bin

c_arith_table :: [114]u32{
	// JPEG Table D.2: `Qe << 16 | next index if MPS << 8 | switch MPS << 7 | next index if LPS`
	0x5a1d0181, 0x2586020e, 0x11140310, 0x080b0412, 0x03d80514, 0x01da0617, 0x00e50719, 0x006f081c,
	0x0036091e, 0x001a0a21, 0x000d0b23, 0x00060c09, 0x00030d0a, 0x00010d0c, 0x5a7f0f8f, 0x3f251024,
	0x2cf21126, 0x207c1227, 0x17b91328, 0x1182142a, 0x0cef152b, 0x09a1162d, 0x072f172e, 0x055c1830,
	0x04061931, 0x03031a33, 0x02401b34, 0x01b11c36, 0x01441d38, 0x00f51e39, 0x00b71f3b, 0x008a203c,
	0x0068213e, 0x004e223f, 0x003b2320, 0x002c0921, 0x5ae125a5, 0x484c2640, 0x3a0d2741, 0x2ef12843,
	0x261f2944, 0x1f332a45, 0x19a82b46, 0x15182c48, 0x11772d49, 0x0e742e4a, 0x0bfb2f4b, 0x09f8304d,
	0x0861314e, 0x0706324f, 0x05cd3330, 0x04de3432, 0x040f3532, 0x03633633, 0x02d43734, 0x025c3835,
	0x01f83936, 0x01a43a37, 0x01603b38, 0x01253c39, 0x00f63d3a, 0x00cb3e3b, 0x00ab3f3d, 0x008f203d,
	0x5b1241c1, 0x4d044250, 0x412c4351, 0x37d84452, 0x2fe84553, 0x293c4654, 0x23794756, 0x1edf4857,
	0x1aa94957, 0x174e4a48, 0x14244b48, 0x119c4c4a, 0x0f6b4d4a, 0x0d514e4b, 0x0bb64f4d, 0x0a40304d,
	0x583251d0, 0x4d1c5258, 0x438e5359, 0x3bdd545a, 0x34ee555b, 0x2eae565c, 0x299a575d, 0x25164756,
	0x557059d8, 0x4ca95a5f, 0x44d95b60, 0x3e225c61, 0x38245d63, 0x32b45e63, 0x2e17565d, 0x56a860df,
	0x4f466165, 0x47e56266, 0x41cf6367, 0x3c3d6468, 0x375e5d63, 0x52316669, 0x4c0f676a, 0x4639686b,
	0x415e6367, 0x56276ae9, 0x50e76b6c, 0x4b85676d, 0x55976d6e, 0x504f6b6f, 0x5a106fee, 0x55226d70,
	0x59eb6ff0, 0x5a1d7171,
}

struct ArithState {
	c          i64 // base of the coding interval and input bits
	a          i64 // size of the coding interval
	ct         int // count of input bits in `c`, -16 before the first 2 bytes
	dc_stats   [4][64]u8
	ac_stats   [4][256]u8
	fixed_bin  u8
	dc_context [4]int
}

fn (d &Decoder) reset_arith() {
	s := &d.arith
	s.c = 0
	s.a = 0
	s.ct = -16
	s.fixed_bin = u8(c_arith_fixed_index)
	is_dc := d.process != .progressive || (d.ss == 0 && d.ah == 0)
	is_ac := d.process != .progressive || d.ss != 0
	for i in 0..d.scan_count {
		c := &d.comps[d.scan_comps[i]]
		if is_dc {
			for k in 0..64 {
				s.dc_stats[c.dc_table][k] = 0
			}
			s.dc_context[i] = 0
		}
		if is_ac {
			for k in 0..256 {
				s.ac_stats[c.ac_table][k] = 0
			}
		}
	}
}

// arith_byte returns the next byte of entropy coded data, or 0 at a marker or the end of the data.
fn (d &Decoder) arith_byte() int {
	if d.marker_hit {
		return 0
	}
	if d.pos >= d.data.len {
		d.marker_hit = true
		d.is_data_end = true
		return 0
	}
	value := int(d.data[d.pos])
	d.pos++
	if value != 0xFF {
		return value
	}
	for d.pos < d.data.len && d.data[d.pos] == 0xFF {
		d.pos++
	}
	if d.pos >= d.data.len {
		d.marker_hit = true
		d.is_data_end = true
		return 0
	}
	if d.data[d.pos] == 0 {
		d.pos++
		return 0xFF
	}
	// keep the marker for `next_marker`
	d.pos--
	d.marker_hit = true
	return 0
}

// arith_decode returns the next decision (0 or 1) with probability estimation state `st`.
fn (d &Decoder) arith_decode(st &u8) int {
	s := &d.arith
	for s.a < 0x8000 {
		s.ct--
		if s.ct < 0 {
			s.c = (s.c << 8) | i64(d.arith_byte())
			s.ct += 8
			if s.ct < 0 {
				s.ct++
				if s.ct == 0 {
					s.a = 0x8000
				}
			}
		}
		s.a <<= 1
	}
	sv := int(*st)
	entry := c_arith_table[sv & 0x7F]
	next_lps := int(entry & 0xFF)
	next_mps := int((entry >> 8) & 0xFF)
	qe := i64(entry >> 16)
	s.a -= qe
	scaled := s.a << s.ct
	if s.c >= scaled {
		s.c -= scaled
		// conditional LPS exchange
		if s.a < qe {
			s.a = qe
			*st = u8((sv & 0x80) ^ next_mps)
		} else {
			s.a = qe
			*st = u8((sv & 0x80) ^ next_lps)
			sv ^= 0x80
		}
	} else if s.a < 0x8000 {
		// conditional MPS exchange
		if s.a < qe {
			*st = u8((sv & 0x80) ^ next_lps)
			sv ^= 0x80
		} else {
			*st = u8((sv & 0x80) ^ next_mps)
		}
	}
	return sv >> 7
}

fn (d &Decoder) arith_decode_dc_diff(table int, ci int) int {
	stats := &d.arith.dc_stats[table][0]
	st := stats + d.arith.dc_context[ci]
	if d.arith_decode(st) == 0 {
		d.arith.dc_context[ci] = 0
		return 0
	}
	sign := d.arith_decode(st + 1)
	st = st + 2 + sign
	m := d.arith_decode(st)
	if m != 0 {
		st = stats + 20
		for d.arith_decode(st) != 0 {
			m <<= 1
			if m == 0x8000 {
				d.is_corrupt = true
				return 0
			}
			st = st + 1
		}
	}
	// conditioning category of the next difference
	if m < (1 << d.arith_dc_low[table]) >> 1 {
		d.arith.dc_context[ci] = 0
	} else if m > (1 << d.arith_dc_high[table]) >> 1 {
		d.arith.dc_context[ci] = 12 + sign * 4
	} else {
		d.arith.dc_context[ci] = 4 + sign * 4
	}
	return d.arith_decode_magnitude(st + 14, m, sign)
}

// arith_decode_magnitude returns the value of magnitude category `m` with the bits of state `st` and `sign`.
fn (d &Decoder) arith_decode_magnitude(st &u8, m int, sign int) int {
	value := m
	bit := m >> 1
	for bit != 0 {
		if d.arith_decode(st) != 0 {
			value |= bit
		}
		bit >>= 1
	}
	value++
	return if sign != 0 { -value } else { value }
}

// arith_decode_ac_value returns the nonzero AC value at zigzag index `k` with states from `st` of table `table`.
fn (d &Decoder) arith_decode_ac_value(table int, st &u8, k int) int {
	sign := d.arith_decode(&d.arith.fixed_bin)
	state := st + 2
	m := d.arith_decode(state)
	if m != 0 && d.arith_decode(state) != 0 {
		m <<= 1
		state = &d.arith.ac_stats[table][if k <= d.arith_ac_k[table] { 189 } else { 217 }]
		for d.arith_decode(state) != 0 {
			m <<= 1
			if m == 0x8000 {
				d.is_corrupt = true
				return 0
			}
			state = state + 1
		}
	}
	return d.arith_decode_magnitude(state + 14, m, sign)
}

fn (d &Decoder) arith_decode_sequential(c &Component, ci int, at int) {
	if d.is_corrupt {
		return
	}
	c.dc_pred = (c.dc_pred + d.arith_decode_dc_diff(c.dc_table, ci)) & 0xFFFF
	c.coefs[at] = i16(c.dc_pred)
	table := c.ac_table
	stats := &d.arith.ac_stats[table][0]
	k := 0
	for k < 63 {
		st := stats + 3 * k
		if d.arith_decode(st) != 0 {
			break // end of block
		}
		for {
			k++
			if d.arith_decode(st + 1) != 0 {
				break
			}
			st = st + 3
			if k >= 63 {
				d.is_corrupt = true
				return
			}
		}
		value := d.arith_decode_ac_value(table, st, k)
		c.coefs[at + c_zigzag[k]] = i16(value)
	}
}

fn (d &Decoder) arith_decode_dc_first(c &Component, ci int, at int) {
	if d.is_corrupt {
		return
	}
	c.dc_pred = (c.dc_pred + d.arith_decode_dc_diff(c.dc_table, ci)) & 0xFFFF
	c.coefs[at] = i16(c.dc_pred << d.al)
}

fn (d &Decoder) arith_decode_dc_refine(c &Component, at int) {
	if d.arith_decode(&d.arith.fixed_bin) != 0 {
		c.coefs[at] = i16(int(c.coefs[at]) | (1 << d.al))
	}
}

fn (d &Decoder) arith_decode_ac_first(c &Component, at int) {
	if d.is_corrupt {
		return
	}
	table := c.ac_table
	stats := &d.arith.ac_stats[table][0]
	for k := d.ss; k <= d.se; k++ {
		st := stats + 3 * (k - 1)
		if d.arith_decode(st) != 0 {
			break // end of band
		}
		for d.arith_decode(st + 1) == 0 {
			st = st + 3
			k++
			if k > d.se {
				d.is_corrupt = true
				return
			}
		}
		value := d.arith_decode_ac_value(table, st, k)
		c.coefs[at + c_zigzag[k]] = i16(value * (1 << d.al))
	}
}

fn (d &Decoder) arith_decode_ac_refine(c &Component, at int) {
	if d.is_corrupt {
		return
	}
	stats := &d.arith.ac_stats[c.ac_table][0]
	bit := 1 << d.al
	// end of band of the previous stage
	last := d.se
	for last > 0 && c.coefs[at + c_zigzag[last]] == 0 {
		last--
	}
	for k := d.ss; k <= d.se; k++ {
		st := stats + 3 * (k - 1)
		if k > last && d.arith_decode(st) != 0 {
			break // end of band
		}
		for {
			index := at + c_zigzag[k]
			value := int(c.coefs[index])
			if value != 0 {
				if d.arith_decode(st + 2) != 0 {
					c.coefs[index] = i16(if value < 0 { value - bit } else { value + bit })
				}
				break
			}
			if d.arith_decode(st + 1) != 0 {
				c.coefs[index] = i16(if d.arith_decode(&d.arith.fixed_bin) != 0 { -bit } else { bit })
				break
			}
			st = st + 3
			k++
			if k > d.se {
				d.is_corrupt = true
				return
			}
		}
	}
}
