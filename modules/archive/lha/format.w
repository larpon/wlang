// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// c_threshold is the shortest match the format encode
c_threshold :: 3

// c_maxmatch is the longest match the format encode
c_maxmatch :: 256

// c_nc is the size of the literal/length alphabet, 0..255 are literals and 256.. are lengths
c_nc :: 255 + c_maxmatch + 2 - c_threshold

c_nt :: 19

c_np_max :: 17

c_cbit :: 9

c_tbit :: 5

// c_max_dicbit is the widest dictionary of any supported method (`-lh7-`, 64 KiB)
c_max_dicbit :: 16

c_max_dicsiz :: 1 << c_max_dicbit

// c_fast_bits is the width of the direct Huffman lookup table (`1 << c_fast_bits` entries).
//
// 9 covers the codes a balanced literal/length tree produces and keeps the table at 512 `u16`s.
// (fits both in cache and stays below the bytecode VM's value stack limit)
c_fast_bits :: 9

c_method_len :: 5

c_common_header_size :: 21

c_level0_min_size :: 22

c_level2_base_size :: 26

c_level2_first_ext :: 24

c_level3_first_ext :: 28

c_level3_base_size :: 32

c_level3_word_size :: 4

// c_max_header_size (level 2 can not be more)
c_max_header_size :: 65535

// c_max_name_size longest path accepted in/out of a header
c_max_name_size :: 4096

// c_path_sep path separator *inside* stored name
c_path_sep :: u8(0xFF)

c_slash :: u8(0x2F)

c_backslash :: u8(0x5C)

c_colon :: u8(0x3A)

c_dot :: u8(0x2E)

// Extended header types

// c_ext_common header CRC-16 (type 0x00)
c_ext_common :: u8(0x00)

// c_ext_filename base name (type 0x01)
c_ext_filename :: u8(0x01)

// c_ext_dirname directory part, `0xFF` separated (type 0x02)
c_ext_dirname :: u8(0x02)

// c_ext_comment uncompressed entry comment (type 0x3F)
c_ext_comment :: u8(0x3F)

// c_ext_dos_attr MS-DOS attribute word (type 0x40)
c_ext_dos_attr :: u8(0x40)

// c_ext_windows_time Windows FILETIME stamps (type 0x41)
c_ext_windows_time :: u8(0x41)

// c_ext_size 64 bit compressed / original sizes (type 0x42)
c_ext_size :: u8(0x42)

// c_ext_unix_perm UNIX mode word (type 0x50)
c_ext_unix_perm :: u8(0x50)

// c_ext_unix_gid_uid UNIX gid and uid (type 0x51)
c_ext_unix_gid_uid :: u8(0x51)

// c_ext_unix_mtime UNIX modification time as `time_t` (type 0x54)
c_ext_unix_mtime :: u8(0x54)

// OS identifiers

pub c_os_generic :: u8(0x00)

pub c_os_msdos :: u8(0x4D) // `M`

pub c_os_unix :: u8(0x55) // `U`

pub c_os_amiga :: u8(0x41) // `A`

pub c_os_macos :: u8(0x6D) // `m`

pub c_os_os2 :: u8(0x32) // `2`

pub c_os_os9 :: u8(0x39) // `9`

pub c_os_human :: u8(0x48) // `H`

pub c_os_cpm :: u8(0x43) // `C`

pub c_os_flex :: u8(0x46) // `F`

pub c_os_java :: u8(0x4A) // `J`

pub c_os_windows :: u8(0x77) // `w`

// c_attr_generic MS-DOS attribute LHa
pub c_attr_generic :: u8(0x20)

// c_attr_directory MS-DOS directory bit
pub c_attr_directory :: u8(0x10)

// c_unix_mode_file default UNIX mode for stored file (`0100644`)
pub c_unix_mode_file :: u16(0o100644)

// c_unix_mode_dir default UNIX mode for stored directory (`040755`)
pub c_unix_mode_dir :: u16(0o040755)

pub enum Method {
	lh0 // stored, as-is, no compression
	lh1 // 4 KiB, adaptive Huffman (LHarc 1.x)
	lh2 // 8 KiB, adaptive Huffman
	lh3 // 8 KiB, static Huffman
	lh4 // 4 KiB, LZSS + static Huffman
	lh5 // 8 KiB, LZSS + static Huffman
	lh6 // 32 KiB, LZSS + static Huffman
	lh7 // 64 KiB, LZSS + static Huffman
	lhd // directory, no data
	lzs // LArc, 2 KiB
	lz4 // LArc, stored
	lz5 // LArc, 4 KiB
	pm0 // PMarc, stored
	pm2 // PMarc, 8 KiB
	unknown
}

pub fn (m Method) id() string {
	return match m {
		.lh0 { '-lh0-' }
		.lh1 { '-lh1-' }
		.lh2 { '-lh2-' }
		.lh3 { '-lh3-' }
		.lh4 { '-lh4-' }
		.lh5 { '-lh5-' }
		.lh6 { '-lh6-' }
		.lh7 { '-lh7-' }
		.lhd { '-lhd-' }
		.lzs { '-lzs-' }
		.lz4 { '-lz4-' }
		.lz5 { '-lz5-' }
		.pm0 { '-pm0-' }
		.pm2 { '-pm2-' }
		.unknown { '-???-' }
	}
}

// name returns a readable name for the method.
//
// NOTE: not called `str` because W reserves the automagic `str()`
pub fn (m Method) name() string {
	return match m {
		.lh0 { 'stored' }
		.lh1 { 'lh1 (4 KiB, adaptive Huffman)' }
		.lh2 { 'lh2 (8 KiB, adaptive Huffman)' }
		.lh3 { 'lh3 (8 KiB, static Huffman)' }
		.lh4 { 'lh4 (4 KiB)' }
		.lh5 { 'lh5 (8 KiB)' }
		.lh6 { 'lh6 (32 KiB)' }
		.lh7 { 'lh7 (64 KiB)' }
		.lhd { 'directory' }
		.lzs { 'lzs (LArc, 2 KiB)' }
		.lz4 { 'lz4 (LArc, stored)' }
		.lz5 { 'lz5 (LArc, 4 KiB)' }
		.pm0 { 'pm0 (PMarc, stored)' }
		.pm2 { 'pm2 (PMarc, 8 KiB)' }
		.unknown { 'unknown' }
	}
}

// dicbit returns log2 of method's dictionary size
pub fn (m Method) dicbit() int {
	return match m {
		.lh1 { 12 }
		.lh2 { 13 }
		.lh3 { 13 }
		.lh4 { 12 }
		.lh5 { 13 }
		.lh6 { 15 }
		.lh7 { 16 }
		.lzs { 11 }
		.lz5 { 12 }
		.pm2 { 13 }
		else { 0 }
	}
}

// is_stored returns `true` if `m` keep data uncompressed
pub fn (m Method) is_stored() bool {
	return m == .lh0 || m == .lz4 || m == .pm0 || m == .lhd
}

// is_readable returns `true` if `m` can unpack.
pub fn (m Method) is_readable() bool {
	return m.is_stored() || m == .lh1 || m == .lh2 || m == .lh3 || m == .lh4 || m == .lh5 || m == .lh6 || m == .lh7 || m == .lzs || m == .lz5
}

// is_writable returns `true` if `m` can pack.
pub fn (m Method) is_writable() bool {
	return m == .lh0 || m == .lhd || m == .lh1 || m == .lh4 || m == .lh5 || m == .lh6 || m == .lh7
}

pub fn method_from_id(p &u8) Method {
	if p[0] != u8(0x2D) || p[4] != u8(0x2D) {
		return .unknown
	}
	a :: p[1]
	b :: p[2]
	c :: p[3]
	if a == u8(0x6C) && b == u8(0x68) { // `lh`
		if c == u8(0x30) {
			return .lh0
		}
		if c == u8(0x31) {
			return .lh1
		}
		if c == u8(0x32) {
			return .lh2
		}
		if c == u8(0x33) {
			return .lh3
		}
		if c == u8(0x34) {
			return .lh4
		}
		if c == u8(0x35) {
			return .lh5
		}
		if c == u8(0x36) {
			return .lh6
		}
		if c == u8(0x37) {
			return .lh7
		}
		if c == u8(0x64) { // `d`
			return .lhd
		}
		return .unknown
	}
	if a == u8(0x6C) && b == u8(0x7A) { // `lz`
		if c == u8(0x73) { // `s`
			return .lzs
		}
		if c == u8(0x34) {
			return .lz4
		}
		if c == u8(0x35) {
			return .lz5
		}
		return .unknown
	}
	if a == u8(0x70) && b == u8(0x6D) { // `pm`
		if c == u8(0x30) {
			return .pm0
		}
		if c == u8(0x32) {
			return .pm2
		}
	}
	return .unknown
}

// Little endian primitives
//
// LHA is little endian, except for the bit stream *inside* a compressed member...

// rd_u16 reads a little endian `u16` at `i`.
fn rd_u16(p &u8, i int) u16 {
	return u16(p[i]) | (u16(p[i + 1]) << u16(8))
}

// rd_u32 reads a little endian `u32` at `i`.
fn rd_u32(p &u8, i int) u32 {
	return u32(p[i]) | (u32(p[i + 1]) << u32(8)) | (u32(p[i + 2]) << u32(16)) | (u32(p[i + 3]) << u32(24))
}

// rd_u64 reads a little endian `u64` at `i`.
fn rd_u64(p &u8, i int) u64 {
	return u64(rd_u32(p, i)) | (u64(rd_u32(p, i + 4)) << u64(32))
}

// wr_u8 writes the byte `v` at `i`.
fn wr_u8(p &u8, i int, v u8) {
	p[i] = v
}

// wr_u16 writes `v` little endian at `i`.
fn wr_u16(p &u8, i int, v u16) {
	p[i] = u8(v)
	p[i + 1] = u8(v >> u16(8))
}

// wr_u32 writes `v` little endian at `i`.
fn wr_u32(p &u8, i int, v u32) {
	p[i] = u8(v)
	p[i + 1] = u8(v >> u32(8))
	p[i + 2] = u8(v >> u32(16))
	p[i + 3] = u8(v >> u32(24))
}

// wr_u64 writes `v` little endian at `i`.
fn wr_u64(p &u8, i int, v u64) {
	wr_u32(p, i, u32(v & u64(0xFFFFFFFF)))
	wr_u32(p, i + 4, u32(v >> u64(32)))
}

// header_checksum returns level 0/1 checksum(s).
fn header_checksum(p &u8, n int) u8 {
	s := 0
	for i in 0..n {
		s = s + int(p[i])
	}
	return u8(s & 0xFF)
}

// str_from copies `n` bytes at `p` into a fresh NUL terminated W string allocated by `a`.
fn str_from(p &u8, n int, a mem.Allocator) string {
	buf := &u8(a.alloc(u64(n + 1)))
	if n > 0 {
		mem.memcpy(buf, p, isize(n))
	}
	buf[n] = 0
	return string{
		str: buf
		len: u32(n)
	}
}

// str_empty returns an empty string allocated by `a`
fn str_empty(a mem.Allocator) string {
	return str_from(nil, 0, a)
}

fn str_nil() string {
	return string{
		str: nil
		len: u32(0)
	}
}

// path_from copies `n` bytes at `p` into a string (+ normalizing path separators into `/`)
fn path_from(p &u8, n int, a mem.Allocator) string {
	s :: str_from(p, n, a)
	b :: &u8(s.str)
	for i in 0..n {
		if b[i] == c_path_sep || b[i] == c_backslash {
			b[i] = c_slash
		}
	}
	return s
}

// path_join_from returns `dir + name` as one string (+ normalizing path separators into `/`)
fn path_join_from(dir &u8, dn int, name &u8, nn int, a mem.Allocator) string {
	buf := &u8(a.alloc(u64(dn + nn + 1)))
	if dn > 0 {
		mem.memcpy(buf, dir, isize(dn))
	}
	if nn > 0 {
		mem.memcpy(buf + dn, name, isize(nn))
	}
	buf[dn + nn] = 0
	for i in 0..dn + nn {
		if buf[i] == c_path_sep || buf[i] == c_backslash {
			buf[i] = c_slash
		}
	}
	return string{
		str: buf
		len: u32(dn + nn)
	}
}
