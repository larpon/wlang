// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// c_sig_local "PK\3\4" local file header signature
c_sig_local :: u32(0x04034B50)

// c_sig_central "PK\1\2" central directory file header signature
c_sig_central :: u32(0x02014B50)

// c_sig_eocd "PK\5\6" end-of-central directory signature
c_sig_eocd :: u32(0x06054B50)

// c_sig_zip64_eocd "PK\6\6" ZIP64 end-of-central directory record signature
c_sig_zip64_eocd :: u32(0x06064B50)

// c_sig_zip64_locator "PK\6\7" ZIP64 end-of-central directory locator signature
c_sig_zip64_locator :: u32(0x07064B50)

// c_sig_data_descriptor optional "PK\7\8" data descriptor signature
c_sig_data_descriptor :: u32(0x08074B50)

// c_local_header_size fixed part of a local file header
c_local_header_size :: 30

// c_central_header_size fixed part of a central directory file header
c_central_header_size :: 46

// c_eocd_size fixed part of the end-of-central directory record
c_eocd_size :: 22

// c_zip64_eocd_size fixed part of the ZIP64 end-of-central directory record
c_zip64_eocd_size :: 56

// c_zip64_locator_size ZIP64 end-of-central directory locator
c_zip64_locator_size :: 20

// c_max_comment_size largest archive comment the format can express (a `u16` length)
c_max_comment_size :: 65535

// c_eocd_search_size is how far back from the end of an archive the EOCD may start
c_eocd_search_size :: c_eocd_size + c_max_comment_size

// c_u32_max "see the ZIP64 extra field" sentinel for 32 bit size/offset fields
c_u32_max :: u32(0xFFFFFFFF)

// c_u16_max "see the ZIP64 record" sentinel for 16 bit count/disk fields
c_u16_max :: u16(0xFFFF)

// c_zip64_threshold value at or above which a size/offset must move to a ZIP64 field
c_zip64_threshold :: u64(0xFFFFFFFF)

// c_max_name_size largest file name the format can express (a `u16` length)
c_max_name_size :: 65535

// General bit flags

// c_flag_encrypted marks an entry whose data is encrypted (bit 0)
c_flag_encrypted :: u16(0x0001)

// c_flag_data_descriptor marks an entry whose sizes and CRC follow the data (bit 3)
c_flag_data_descriptor :: u16(0x0008)

// c_flag_strong_encryption marks strongly encrypted data (bit 6)
c_flag_strong_encryption :: u16(0x0040)

// c_flag_utf8 marks the name and comment as UTF-8 rather than CP437 (bit 11, "EFS")
c_flag_utf8 :: u16(0x0800)

// c_flag_masked_values marks headers whose values are hidden by strong encryption (bit 13)
c_flag_masked_values :: u16(0x2000)

// Extra field header ids

// c_extra_zip64 ZIP64 extended information extra field id
c_extra_zip64 :: u16(0x0001)

// c_extra_zip64_max_size largest ZIP64 extra field payload (3 x u64 + 1 x u32)
c_extra_zip64_max_size :: 28

// c_extra_ext_timestamp Info-ZIP "extended timestamp" extra field id
c_extra_ext_timestamp :: u16(0x5455)

// c_extra_unix_uid_gid Info-ZIP "new Unix" uid/gid extra field id
c_extra_unix_uid_gid :: u16(0x7875)

// c_extra_header_size id + size prefix every extra field carries
c_extra_header_size :: 4

// Versions

// c_version_default is "2.0", the minimum for a DEFLATE entry
c_version_default :: u16(20)

// c_version_zip64 is "4.5", the minimum for anything using ZIP64 records
c_version_zip64 :: u16(45)

// c_made_by_unix puts host system 3 (UNIX) in the high byte of "version made by"
c_made_by_unix :: u16(3) << u16(8)

// External attributes

// c_dos_attr_directory MS-DOS directory bit, in the low byte of the external attributes
c_dos_attr_directory :: u32(0x10)

// c_unix_mode_shift moves a UNIX `st_mode` into the high 16 bits of the external attributes
c_unix_mode_shift :: u32(16)

// c_unix_mode_file default UNIX mode for a stored file (`0100644`)
c_unix_mode_file :: u32(0o100644)

// c_unix_mode_dir default UNIX mode for a stored directory (`040755`)
c_unix_mode_dir :: u32(0o040755)

pub enum Method {
	stored    = 0
	shrunk    = 1
	reduced_1 = 2
	reduced_2 = 3
	reduced_3 = 4
	reduced_4 = 5
	imploded  = 6
	deflate   = 8
	deflate64 = 9
	bzip2     = 12
	lzma      = 14
	zstd      = 93
	xz        = 95
	jpeg      = 96
	wavpack   = 97
	ppmd      = 98
	aex       = 99 // AE-x encryption marker
}

// name returns the method's name as it appears in the format documentation.
//
// NOTE: not called `str` because W reserves the automagic `str()`
pub fn (m &Method) name() string {
	return match m {
		.stored { 'stored' }
		.shrunk { 'shrunk' }
		.reduced_1 { 'reduced-1' }
		.reduced_2 { 'reduced-2' }
		.reduced_3 { 'reduced-3' }
		.reduced_4 { 'reduced-4' }
		.imploded { 'imploded' }
		.deflate { 'deflate' }
		.deflate64 { 'deflate64' }
		.bzip2 { 'bzip2' }
		.lzma { 'lzma' }
		.zstd { 'zstd' }
		.xz { 'xz' }
		.jpeg { 'jpeg' }
		.wavpack { 'wavpack' }
		.ppmd { 'ppmd' }
		.aex { 'ae-x' }
	}
}

// method_name returns a human readable name for the raw method number `m`
pub fn method_name(m u16) string {
	return match int(m) {
		0 { 'stored' }
		1 { 'shrunk' }
		2, 3, 4, 5 { 'reduced' }
		6 { 'imploded' }
		8 { 'deflate' }
		9 { 'deflate64' }
		10 { 'pkware-implode' }
		12 { 'bzip2' }
		14 { 'lzma' }
		16 { 'cmpsc' }
		18 { 'terse' }
		19 { 'lz77' }
		93 { 'zstd' }
		94 { 'mp3' }
		95 { 'xz' }
		96 { 'jpeg' }
		97 { 'wavpack' }
		98 { 'ppmd' }
		99 { 'ae-x' }
		else { 'unknown' }
	}
}

// Little endian primitives
//
// ZIP is little endian everywhere

// rd_u8 reads the byte at `i`.
fn rd_u8(p &u8, i int) u8 {
	return p[i]
}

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

// c_dos_epoch_year is the first year an MS-DOS date can express
c_dos_epoch_year :: 1980

// dos_time packs a wall clock time into the MS-DOS format ZIP uses
//
// Seconds have two second resolution, which is a property of the format, not of this code.
pub fn dos_time(hour int, minute int, second int) u16 {
	h :: clamp_int(hour, 0, 23)
	m :: clamp_int(minute, 0, 59)
	s :: clamp_int(second, 0, 59)
	return u16((h << 11) | (m << 5) | (s >> 1))
}

// dos_date packs a calendar date into the MS-DOS format ZIP uses.
//
// Dates before 1980 cannot be expressed and are clamped to 1980-01-01.
pub fn dos_date(year int, month int, day int) u16 {
	y :: clamp_int(year - c_dos_epoch_year, 0, 127)
	m :: clamp_int(month, 1, 12)
	d :: clamp_int(day, 1, 31)
	return u16((y << 9) | (m << 5) | d)
}

// dos_time_hour returns the hour of a packed MS-DOS time.
pub fn dos_time_hour(t u16) int {
	return int(t >> u16(11)) & 31
}

// dos_time_minute returns the minute of a packed MS-DOS time.
pub fn dos_time_minute(t u16) int {
	return int(t >> u16(5)) & 63
}

// dos_time_second returns the second of a packed MS-DOS time (always even).
pub fn dos_time_second(t u16) int {
	return (int(t) & 31) * 2
}

// dos_date_year returns the year of a packed MS-DOS date.
pub fn dos_date_year(d u16) int {
	return int(d >> u16(9)) + c_dos_epoch_year
}

// dos_date_month returns the month (1-12) of a packed MS-DOS date.
pub fn dos_date_month(d u16) int {
	return int(d >> u16(5)) & 15
}

// dos_date_day returns the day of month of a packed MS-DOS date.
pub fn dos_date_day(d u16) int {
	return int(d) & 31
}

// clamp_int returns `v` limited to `lo .. hi`.
fn clamp_int(v int, lo int, hi int) int {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

// str_from copies `n` bytes at `p` into a fresh NUL terminated W string allocated via `a`.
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

// str_empty returns an empty, independently allocated string.
fn str_empty(a mem.Allocator) string {
	return str_from(nil, 0, a)
}

// str_nil returns a string that owns nothing.
fn str_nil() string {
	return string{
		str: nil
		len: u32(0)
	}
}
