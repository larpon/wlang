// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

$load './crc16_table.w'

// CRC-16
pub c_crc16_table_len :: 256

// crc16_begin returns the starting CRC-16 accumulator
pub fn crc16_begin() u16 {
	return u16(0)
}

// crc16_end finalizes an accumulator into the CRC-16 value.
//
// CRC-16/ARC has no final xor, so the accumulator *is* the value. The function exists to make crc16 API similar to `crc32*`.
pub fn crc16_end(crc u16) u16 {
	return crc
}

// crc16_update updates `n` bytes at `p` in the running accumulator `crc`.
pub fn crc16_update(crc u16, p &u8, n int) u16 {
	c := crc
	for i in 0..n {
		c = c_crc16_t0[int((c ^ u16(p[i])) & u16(0xFF))] ^ (c >> u16(8))
	}
	return c
}

// crc16 returns complete CRC-16 of `n` bytes at `p`.
pub fn crc16(p &u8, n int) u16 {
	return crc16_end(crc16_update(crc16_begin(), p, n))
}

// crc16_bytes returns complete CRC-16 of `b`.
pub fn crc16_bytes(b []u8) u16 {
	if b.len == 0 {
		return crc16_end(crc16_begin())
	}
	return crc16(&u8(b.data), b.len)
}

// crc16_string returns complete CRC-16 of the bytes of `s`.
pub fn crc16_string(s string) u16 {
	if s.len == u32(0) {
		return crc16_end(crc16_begin())
	}
	return crc16(&u8(s.str), int(s.len))
}

// crc16_table returns the 256 entry table for polynomial `poly`.
pub fn crc16_table(poly u16) [c_crc16_table_len]u16 {
	out := [c_crc16_table_len]u16{}
	for n in 0..c_crc16_table_len {
		c := u16(n)
		for _ in 0..8 {
			if (c & u16(1)) != u16(0) {
				c = poly ^ (c >> u16(1))
			} else {
				c = c >> u16(1)
			}
		}
		out[n] = c
	}
	return out
}

// Crc16 is a CRC-16 of a user specified polynomial.
//
// Crc16 can be freed with `free()`
//
// NOTE: table is currently heap allocated and not fixed-size arrays because W's bytecode VM's stack...
pub struct Crc16 {
	poly      u16
	table     &u16
	allocator mem.Allocator
}

// new_crc16 returns a `Crc16` for polynomial `poly` (includes generated table).
//
// `crc.new_crc16(crc.c_poly_kermit)` gives CRC-16/KERMIT so you can pass any polynomial you like.
pub fn new_crc16(poly u16, a mem.Allocator) !&Crc16 {
	alloc :: __pick_allocator(a, context.@allocator)
	table := &u16(alloc.alloc(u64(c_crc16_table_len) * u64(2)))
	if table == nil {
		return error('hash.crc: cannot allocate CRC-16 table')
	}
	c := &Crc16{
		poly:       poly
		table:      table
		allocator:  alloc
		@allocator: alloc
	}
	c.generate_table(poly)
	return c
}

// generate_table regenerates `c`'s table for the reflected polynomial `poly`.
pub fn (c &Crc16) generate_table(poly u16) {
	c.poly = poly
	for n in 0..c_crc16_table_len {
		v := u16(n)
		for _ in 0..8 {
			if (v & u16(1)) != u16(0) {
				v = poly ^ (v >> u16(1))
			} else {
				v = v >> u16(1)
			}
		}
		c.table[n] = v
	}
}

pub fn (c &Crc16) polynomial() u16 {
	return c.poly
}

pub fn (c &Crc16) table_entry(i int) !u16 {
	if i < 0 || i >= c_crc16_table_len {
		return error('hash.crc: table entry [${i}] is out of range'@error)
	}
	return c.table[i]
}

// begin returns starting accumulator for `c`.
pub fn (c &Crc16) begin() u16 {
	return u16(0)
}

// end finalizes accumulator into the checksum value.
// NOTE: end returns `crc` it is here for Crc32 API similarity...
pub fn (c &Crc16) end(crc u16) u16 {
	return crc
}

// update updates `n` bytes at `p` into accumulator `crc`.
pub fn (c &Crc16) update(crc u16, p &u8, n int) u16 {
	t :: c.table
	v := crc
	for i in 0..n {
		v = t[int((v ^ u16(p[i])) & u16(0xFF))] ^ (v >> u16(8))
	}
	return v
}

// sum returns complete checksum of `n` bytes at `p`.
pub fn (c &Crc16) sum(p &u8, n int) u16 {
	return c.end(c.update(c.begin(), p, n))
}

// checksum returns complete checksum of `b`.
pub fn (c &Crc16) checksum(b []u8) u16 {
	if b.len == 0 {
		return c.end(c.begin())
	}
	return c.sum(&u8(b.data), b.len)
}

// checksum_string returns complete checksum of bytes in `s`.
pub fn (c &Crc16) checksum_string(s string) u16 {
	if s.len == u32(0) {
		return c.end(c.begin())
	}
	return c.sum(&u8(s.str), int(s.len))
}

// free releases `c`'s resources including `c` itself.
pub fn (c &Crc16) free() {
	if c.table != nil {
		c.allocator.free(c.table)
		c.table = nil
	}
	c.allocator.free(c)
}
