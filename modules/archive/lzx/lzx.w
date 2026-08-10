// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A (pure) W module for reading Amiga era `.lzx` archives
//
// Example:
// ```w
// $import archive.lzx
//
// fn main() {
//   r := lzx.new_file_reader('data.lzx') or { panic(err.msg()) }
//   defer { r.free() }
//   for i in 0 .. r.len() {
//     e := r.entry(i) or { continue }
//     println('${e.name} ${e.uncompressed_size}')
//   }
// }
// ```
//
// Features:
//  * "store" and "normal" (LZX) members.
//  * "Merged members" support: LZX packs small files into one stream.
//  * CRC-32 on both the headers and the data (checked while reading).
//  * Amiga file attributes and time stamps.
//  * Untrusted archives:
//    - `is_safe_path` and `extract_all` skips entries that try to escape the destination directory.
//
// Not supported:
//  * Writing. LZX compression format documentation is hard to find anything on.
//  * Encrypted and damage protected archives.
//
// Performance is pretty good if compiled/used via W's C backend.
$import mem
$import time

pub c_err_generic :: 1

pub c_err_cancelled :: 2

pub c_err_bad_format :: 3

pub c_err_unsupported :: 4

pub c_err_checksum :: 5

pub c_err_io :: 6

// c_magic is the three bytes every archive starts with, `LZX`
c_magic_l :: u8(0x4C)

c_magic_z :: u8(0x5A)

c_magic_x :: u8(0x58)

// c_info_header_size fixed part at the very start of an archive
c_info_header_size :: 10

// c_entry_header_size fixed part of a member header, name and comment follow it
c_entry_header_size :: 31

// c_max_name_size longest path accepted in/out of a header
c_max_name_size :: 255

// c_flag_merged marks a member packed together with ones around it
c_flag_merged :: u8(0x01)

// Attribute bits, as Amiga file systems order them
pub c_attr_read :: u8(0x01)

pub c_attr_write :: u8(0x02)

pub c_attr_delete :: u8(0x04)

pub c_attr_execute :: u8(0x08)

pub c_attr_archive :: u8(0x10)

pub c_attr_hold :: u8(0x20)

pub c_attr_script :: u8(0x40)

pub c_attr_pure :: u8(0x80)

c_slash :: u8(0x2F)

c_backslash :: u8(0x5C)

c_colon :: u8(0x3A)

c_dot :: u8(0x2E)

pub enum Method {
	store  = 0
	normal = 2
	unknown
}

// name returns a readable name for the method.
//
// NOTE: not called `str` because W reserves the automagic `str()`
pub fn (m Method) name() string {
	return match m {
		.store { 'store' }
		.normal { 'normal' }
		.unknown { 'unknown' }
	}
}

// is_readable returns `true` if `m` can unpack.
pub fn (m Method) is_readable() bool {
	return m == .store || m == .normal
}

pub fn method_from_id(v u8) Method {
	if v == u8(0) {
		return .store
	}
	if v == u8(2) {
		return .normal
	}
	return .unknown
}

pub enum Op {
	scan
	extract
}

pub struct Progress {
	op          Op
	entry_index int // index of the entry being processed, `-1` if not entry specific
	entry_count int // number of entries in the operation, `0` if not known
	entry_name  string // name of the entry being processed, empty if not entry specific
	entry_done  u64
	entry_total u64
	total_done  u64
	total_total u64
}

// percent returns the whole operation's progress as 0..100, or `0` (if total is unknown).
pub fn (p &Progress) percent() int {
	if p.total_total == u64(0) {
		return 0
	}
	if p.total_done >= p.total_total {
		return 100
	}
	return int((p.total_done * u64(100)) / p.total_total)
}

// entry_percent returns the current entry's progress as 0..100, or `0` if unknown.
pub fn (p &Progress) entry_percent() int {
	if p.entry_total == u64(0) {
		return 0
	}
	if p.entry_done >= p.entry_total {
		return 100
	}
	return int((p.entry_done * u64(100)) / p.entry_total)
}

pub alias ProgressFn = fn (p Progress, user_data &void) bool

// c_default_chunk_size is how many bytes are moved per I/O / codec step
pub c_default_chunk_size :: 64 * 1024

// Options configures a `Reader`.
//
// ```w
// r := lzx.new_file_reader('a.lzx', on_progress: my_cb, user_data: &state)!
// ```
@[params]
pub struct Options {
	allocator    mem.Allocator
	on_progress  ProgressFn
	user_data    &void // for `on_progress`
	chunk_size   int = c_default_chunk_size // bytes per I/O / codec step
	verify_crc   bool = true // check CRC-32 while extracting
	verify_names bool = true // check the CRC-32 a member header carries for itself
}

// chunk returns a sane chunk size for `o`.
fn (o &Options) chunk() int {
	if o.chunk_size < 1024 {
		return c_default_chunk_size
	}
	if o.chunk_size > 16 * 1024 * 1024 {
		return 16 * 1024 * 1024
	}
	return o.chunk_size
}

// Little endian primitives
//
// LZX stores its sizes little endian, only packed time stamp is big endian

// rd_u16 reads a little endian `u16` at `i`.
fn rd_u16(p &u8, i int) u16 {
	return u16(p[i]) | (u16(p[i + 1]) << u16(8))
}

// rd_u32 reads a little endian `u32` at `i`.
fn rd_u32(p &u8, i int) u32 {
	return u32(p[i]) | (u32(p[i + 1]) << u32(8)) | (u32(p[i + 2]) << u32(16)) | (u32(p[i + 3]) << u32(24))
}

// rd_u32_be reads a big endian `u32` at `i`.
fn rd_u32_be(p &u8, i int) u32 {
	return (u32(p[i]) << u32(24)) | (u32(p[i + 1]) << u32(16)) | (u32(p[i + 2]) << u32(8)) | u32(p[i + 3])
}

// unix_from_lzx_date returns the UTC Unix timestamp of a packed LZX time stamp.
pub fn unix_from_lzx_date(t u32) i64 {
	year :: int((t >> u32(17)) & u32(63)) + 1970
	month :: int((t >> u32(23)) & u32(15)) + 1
	day :: int((t >> u32(27)) & u32(31))
	hour :: int((t >> u32(12)) & u32(31))
	minute :: int((t >> u32(6)) & u32(63))
	second :: int(t & u32(63))
	d :: if day < 1 { 1 } else { day }
	m :: if month < 1 || month > 12 { 1 } else { month }
	return time.days_from_civil(year, m, d) * time.c_secs_per_day + i64(hour) * i64(3600) + i64(minute) * i64(60) + i64(second)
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
		if b[i] == c_backslash {
			b[i] = c_slash
		}
	}
	return s
}

$load './decode.w'
$load './reader.w'
$load './extract.w'
