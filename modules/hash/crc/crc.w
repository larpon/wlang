// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `crc` computes "cyclic redundancy checks"
//
// The free `crc32*` functions use CRC-32/ISO-HDLC / 0xEDB88320 polynomial with `0xFFFFFFFF`.
// The CRC used by ZIP, gzip, PNG and Ethernet, it is the one identified by `crc32_string('123456789') == 0xCBF43926`.
//
// W has these tables as (`::`) constants calls to those need no setup and no allocation.
//
// ```w
// $import hash.crc
//
// fn main() {
//   println(crc.crc32_string('hello').hex())
// }
// ```
//
// For other polynomials you can get a `Crc32` handle. It generates its own tables.
//
// ```w
// c := crc.new_crc32(crc.c_poly_castagnoli) or { panic(err.msg()) }
// println(c.checksum(data).hex())
// c.free()
// ```
$import mem

$load './crc32_table.w'

// Polynomials
// least significant bit first, which is what the below algorithm expects

// c_poly_ieee is CRC-32/ISO-HDLC, used by ZIP, gzip, PNG and Ethernet
pub c_poly_ieee :: u32(0xEDB88320)

// c_poly_castagnoli is CRC-32C, used by iSCSI, ext4, Btrfs and SCTP
pub c_poly_castagnoli :: u32(0x82F63B78)

// c_poly_koopman is Koopman's polynomial
pub c_poly_koopman :: u32(0xEB31D82E)

pub c_crc_slices :: 8

pub c_crc_table_len :: 256

// crc32_begin returns the starting CRC-32 accumulator
pub fn crc32_begin() u32 {
	return u32(0xFFFFFFFF)
}

// crc32_end finalizes an accumulator into the CRC-32 value
pub fn crc32_end(crc u32) u32 {
	return crc ^ u32(0xFFFFFFFF)
}

// crc32_update updates `n` bytes at `p` in the running accumulator `crc`.
pub fn crc32_update(crc u32, p &u8, n int) u32 {
	c := crc
	i := 0
	last :: n - 8
	for i <= last {
		a0 :: c ^ u32(p[i]) ^ (u32(p[i + 1]) << u32(8)) ^ (u32(p[i + 2]) << u32(16)) ^ (u32(p[i + 3]) << u32(24))
		c = c_crc32_t7[int(a0 & u32(0xFF))] ^ c_crc32_t6[int((a0 >> u32(8)) & u32(0xFF))] ^ c_crc32_t5[int((a0 >> u32(16)) & u32(0xFF))] ^ c_crc32_t4[int((a0 >> u32(24)) & u32(0xFF))] ^ c_crc32_t3[int(p[i + 4])] ^ c_crc32_t2[int(p[i + 5])] ^ c_crc32_t1[int(p[i + 6])] ^ c_crc32_t0[int(p[i + 7])]
		i = i + 8
	}
	for i < n {
		c = c_crc32_t0[int((c ^ u32(p[i])) & u32(0xFF))] ^ (c >> u32(8))
		i++
	}
	return c
}

// crc32 returns complete CRC-32 of `n` bytes at `p`.
pub fn crc32(p &u8, n int) u32 {
	return crc32_end(crc32_update(crc32_begin(), p, n))
}

// crc32_bytes returns complete CRC-32 of `b`.
pub fn crc32_bytes(b []u8) u32 {
	if b.len == 0 {
		return crc32_end(crc32_begin())
	}
	return crc32(&u8(b.data), b.len)
}

// crc32_string returns complete CRC-32 of the bytes of `s`.
pub fn crc32_string(s string) u32 {
	if s.len == u32(0) {
		return crc32_end(crc32_begin())
	}
	return crc32(&u8(s.str), int(s.len))
}

pub fn crc32_table(poly u32) [c_crc_table_len]u32 {
	out := [c_crc_table_len]u32{}
	for n in 0..c_crc_table_len {
		c := u32(n)
		for _ in 0..8 {
			if (c & u32(1)) != u32(0) {
				c = poly ^ (c >> u32(1))
			} else {
				c = c >> u32(1)
			}
		}
		out[n] = c
	}
	return out
}

pub fn crc32_table_next(first [c_crc_table_len]u32, prev [c_crc_table_len]u32) [c_crc_table_len]u32 {
	out := [c_crc_table_len]u32{}
	for n in 0..c_crc_table_len {
		p :: prev[n]
		out[n] = first[int(p & u32(0xFF))] ^ (p >> u32(8))
	}
	return out
}

// Arbitrary polynomials
// Crc32 is a CRC-32 over user specified polynomial.
//
// Crc32 can be freed with `free()`
//
// NOTE: tables is in heap memory instead of a fixed array to ease the pressure of W's bytecode VM's stack...
pub struct Crc32 {
	poly      u32
	tables    &u32
	allocator mem.Allocator
}

// new_crc32 returns a `Crc32` for reflected polynomial `poly` (with tables generated).
//
// `crc.new_crc32(crc.c_poly_castagnoli)` gives CRC-32C so you can pass any reflected polynomial you like.
pub fn new_crc32(poly u32, a mem.Allocator) !&Crc32 {
	alloc :: __pick_allocator(a, context.@allocator)
	tables := &u32(alloc.alloc(u64(c_crc_slices) * u64(c_crc_table_len) * u64(4)))
	if tables == nil {
		return error('hash.crc: cannot allocate the CRC-32 tables')
	}
	c := &Crc32{
		poly:       poly
		tables:     tables
		allocator:  alloc
		@allocator: alloc
	}
	c.generate_table(poly)
	return c
}

// generate_table regenerates `c`'s tables for the reflected polynomial `poly`.
pub fn (c &Crc32) generate_table(poly u32) {
	c.poly = poly
	for n in 0..c_crc_table_len {
		v := u32(n)
		for _ in 0..8 {
			if (v & u32(1)) != u32(0) {
				v = poly ^ (v >> u32(1))
			} else {
				v = v >> u32(1)
			}
		}
		c.tables[n] = v
	}
	for k in 1..c_crc_slices {
		base :: (k - 1) * c_crc_table_len
		next :: k * c_crc_table_len
		for n in 0..c_crc_table_len {
			p :: c.tables[base + n]
			c.tables[next + n] = c.tables[int(p & u32(0xFF))] ^ (p >> u32(8))
		}
	}
}

pub fn (c &Crc32) polynomial() u32 {
	return c.poly
}

pub fn (c &Crc32) table_entry(k int, i int) !u32 {
	if k < 0 || k >= c_crc_slices || i < 0 || i >= c_crc_table_len {
		return error('hash.crc: table entry [${k}][${i}] is out of range'@error)
	}
	return c.tables[k * c_crc_table_len + i]
}

// begin returns the starting accumulator for `c`.
pub fn (c &Crc32) begin() u32 {
	return u32(0xFFFFFFFF)
}

// end finalizes an accumulator into the checksum value.
pub fn (c &Crc32) end(crc u32) u32 {
	return crc ^ u32(0xFFFFFFFF)
}

// update updates `n` bytes at `p` into the accumulator `crc`.
pub fn (c &Crc32) update(crc u32, p &u8, n int) u32 {
	t :: c.tables
	v := crc
	i := 0
	last :: n - 8
	for i <= last {
		a0 :: v ^ u32(p[i]) ^ (u32(p[i + 1]) << u32(8)) ^ (u32(p[i + 2]) << u32(16)) ^ (u32(p[i + 3]) << u32(24))
		v = t[7 * c_crc_table_len + int(a0 & u32(0xFF))] ^ t[6 * c_crc_table_len + int((a0 >> u32(8)) & u32(0xFF))] ^ t[5 * c_crc_table_len + int((a0 >> u32(16)) & u32(0xFF))] ^ t[4 * c_crc_table_len + int((a0 >> u32(24)) & u32(0xFF))] ^ t[3 * c_crc_table_len + int(p[i + 4])] ^ t[2 * c_crc_table_len + int(p[i + 5])] ^ t[1 * c_crc_table_len + int(p[i + 6])] ^ t[int(p[i + 7])]
		i = i + 8
	}
	for i < n {
		v = t[int((v ^ u32(p[i])) & u32(0xFF))] ^ (v >> u32(8))
		i++
	}
	return v
}

// sum returns the complete checksum of the `n` bytes at `p`.
pub fn (c &Crc32) sum(p &u8, n int) u32 {
	return c.end(c.update(c.begin(), p, n))
}

// checksum returns the complete checksum of `b`.
pub fn (c &Crc32) checksum(b []u8) u32 {
	if b.len == 0 {
		return c.end(c.begin())
	}
	return c.sum(&u8(b.data), b.len)
}

// checksum_string returns the complete checksum of the bytes of `s`.
pub fn (c &Crc32) checksum_string(s string) u32 {
	if s.len == u32(0) {
		return c.end(c.begin())
	}
	return c.sum(&u8(s.str), int(s.len))
}

// free releases `c`'s tables and `c` itself.
pub fn (c &Crc32) free() {
	if c.tables != nil {
		c.allocator.free(c.tables)
		c.tables = nil
	}
	c.allocator.free(c)
}
