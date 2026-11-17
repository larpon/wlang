// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A (pure) W module for reading and writing `.zip` archives
//
// Archives are used via "handles".
//
// `Reader` use `io.Reader`
// `Writer` use `io.Writer`
//
// Example:
// ```w
// $import archive.zip
//
// fn main() {
//   r := zip.new_reader_from_file('data.zip') or { panic(err.msg()) }
//   defer { r.free() }
//   for i in 0 .. r.len() {
//     e := r.entry(i) or { continue }
//     println('${e.name} ${e.uncompressed_size}')
//   }
// }
// ```
//
// Features:
//  * Local file headers, central directory and end-of-central directory record.
//  * CRC-32 checks on everything read and written.
//  * ZIP64: for large file/archive support.
//  * "stored" and "deflate" compression methods, both directions.
//  * Support for data descriptor (general purpose bit 3).
//  * UTF-8 names (bit 11), archive and entry comments.
//  * MS-DOS timestamps.
//  * UNIX permissions via external attributes.
//  * Archives with data "in front" of them, as produced by self extracting stubs.
//  * Data alignment of stored entries with the Android extra field `0xD935` (like `zipalign -p`).
//  * Copying entries from a `Reader` to a `Writer` without inflating or deflating them.
//  * Untrusted archives:
//    - `is_safe_path` and `extract_all` refuse entries that escape the destination directory ("zip slip").
//
// Currently not supported:
//  * Encryption. Encrypted entries are detected and reported with `c_err_unsupported`.
//    Neither ZipCrypto nor AES is implemented.
//  * Compression methods other than "stored" and "deflate" (bzip2, LZMA, zstd, Deflate64, ...).
//  * Multi disk / spanned archives.
//
// Performance is pretty good if compiled/used via W's C backend.
$import mem

pub c_err_generic :: 1

pub c_err_cancelled :: 2

pub c_err_bad_format :: 3

pub c_err_unsupported :: 4

pub c_err_checksum :: 5

pub c_err_io :: 6

pub enum Op {
	scan
	extract
	add
	finalize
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

pub enum Zip64Mode {
	auto // ZIP64 for entries and trailers that need it (default)
	never // never ZIP64 (fail if value does not fit 32 bits)
	always // always ZIP64 records - also for small archives
}

// Options configures an `Reader` or an `Writer`.
//
// ```w
// r := zip.new_file_reader('a.zip', on_progress: my_cb, user_data: &state)!
// ```
@[params]
pub struct Options {
	allocator   mem.Allocator
	on_progress ProgressFn
	user_data   &void // for `on_progress`
	chunk_size  int = c_default_chunk_size // bytes per I/O / codec step
	level       int = 6 // deflate level, 0 (store) .. 9 (best)
	zip64       Zip64Mode = .auto
	verify_crc  bool = true // check CRC-32 while extracting
	align       int // data alignment of stored entries written, `0` or `1` for none
	align_so    int // data alignment of stored `.so` entries written, `0` to use `align`
}

fn (o &Options) effective_chunk_size() int {
	if o.chunk_size < 1024 {
		return c_default_chunk_size
	}
	if o.chunk_size > 64 * 1024 * 1024 {
		return 64 * 1024 * 1024
	}
	return o.chunk_size
}

$load './format.w'
$load './inflate.w'
$load './deflate_table.w'
$load './deflate.w'
$load './reader.w'
$load './extract.w'
$load './writer.w'
