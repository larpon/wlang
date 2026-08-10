// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A (pure) W module for reading and writing `.lha` / `.lzh` archives
//
// Archives are used via "handles".
//
// `Reader` use `io.Reader`
// `Writer` use `io.Writer`
//
// Example:
// ```w
// $import archive.lha
//
// fn main() {
//   r := lha.new_file_reader('data.lha') or { panic(err.msg()) }
//   defer { r.free() }
//   for i in 0 .. r.len() {
//     e := r.entry(i) or { continue }
//     println('${e.name} ${e.uncompressed_size}')
//   }
// }
// ```
//
// Features:
//  * Header level 0, 1, 2 and 3 decompression/reading. Header level 0, 1 and 2 compression/writing.
//  * Extended headers: file name, directory, comment, UNIX permission/owner/time, MS-DOS attributes,
//    Windows FILETIME stamps and the 64 bit size header.
//  * CRC-16 checks on contents of read/write and level 0/1 header checksum.
//  * Should read all LHA and LArc types:
//    - `-lh0-`, `-lz4-`, `-pm0-` and `-lhd-`.
//    - `-lh1-` and `-lh2-`, LZSS with adaptive Huffman code (4 KiB and 8 KiB).
//    - `-lh3-`, LZSS with static Huffman code (8 KiB).
//    - `-lh4-`, `-lh5-`, `-lh6-` and `-lh7-`, LZSS with static Huffman code (4 KiB to 64 KiB).
//    - `-lzs-` and `-lz5-`, LArc's LZSS (2 KiB and 4 KiB).
//  * Writes `-lh0-`, `-lhd-`, `-lh1-`, `-lh4-`, `-lh5-`, `-lh6-` and `-lh7-`.
//  * Names stored with format `0xFF` separator but converted to `/` when read.
//  * Untrusted archives:
//    - `is_safe_path` and `extract_all` block entries with weird escapes.
//
// Not supported:
//  * `-pm2-` (PMarc a different archiver?) is reported with `c_err_unsupported`.
//  * Multi volume archives.
//
// Performance is pretty good if compiled/used via W's C backend.
$import mem

pub c_err_generic :: 1

pub c_err_cancelled :: 2

pub c_err_bad_format :: 3

pub c_err_unsupported :: 4

pub c_err_checksum :: 5

pub c_err_io :: 6

$load './format.w'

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

// Options configures a `Reader` or a `Writer`.
//
// ```w
// r := lha.new_file_reader('a.lha', on_progress: my_cb, user_data: &state)!
// ```
@[params]
pub struct Options {
	allocator    mem.Allocator
	on_progress  ProgressFn
	user_data    &void // for `on_progress`
	chunk_size   int = c_default_chunk_size // bytes per I/O / codec step
	method       Method = .lh5
	level        int = 6 // 0 (store) .. 9 (best)
	header_level int = 1
	verify_crc   bool = true // check CRC-16 while *extracting*
}

// chunk returns a sane chunk size for `o`.
fn (o &Options) chunk() int {
	if o.chunk_size < 1024 {
		return c_default_chunk_size
	}
	if o.chunk_size > 64 * 1024 * 1024 {
		return 64 * 1024 * 1024
	}
	return o.chunk_size
}

$load './decode.w'
$load './dhuff.w'
$load './shuff.w'
$load './larc.w'
$load './encode.w'
$load './reader.w'
$load './extract.w'
$load './writer.w'
