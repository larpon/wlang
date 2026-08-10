// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import io

$import hash.crc
$import os
$import archive.member

fn (r &Reader) decoder(dst &io.Writer) !&Decoder {
	if r.dec == nil {
		r.dec = new_decoder(r.src, dst, r.opts)!
	} else {
		r.dec.retarget(dst)
	}
	return r.dec
}

// copy_stored copies `n` raw bytes from `at` to `dst`.
fn (r &Reader) copy_stored(at u64, n u64, dst &io.Writer, e Entry, index int) !u16 {
	chunk :: r.opts.chunk()
	buf := &u8(r.allocator.alloc(u64(chunk)))
	if buf == nil {
		return error('lha: could not allocate ${chunk} byte copy buffer'@error, code: c_err_io)
	}
	defer {
		r.allocator.free(buf)
	}
	sum := crc.crc16_begin()
	left := n
	off := at
	for left > u64(0) {
		want := chunk
		if u64(want) > left {
			want = int(left)
		}
		r.src.read_at(off, buf, want)!
		sum = crc.crc16_update(sum, buf, want)
		if dst != nil {
			dst.write(buf, want)!
		}
		off = off + u64(want)
		left = left - u64(want)
		if r.opts.on_progress != nil {
			ok :: r.opts.on_progress(Progress{
				op:          .extract
				entry_index: index
				entry_count: r.entries.len
				entry_name:  e.name
				entry_done:  n - left
				entry_total: n
				total_done:  n - left
				total_total: n
			}, r.opts.user_data)
			if !ok {
				return error('lha: extracting "${e.name}" was canceled'@error, code: c_err_cancelled)
			}
		}
	}
	return crc.crc16_end(sum)
}

// extract_to_writer writes the decompressed contents of `i` to `dst`.
// extract_to_writer returns the number of bytes written.
// Pass `nil` as `dst` to verify entry (without getting a result).
pub fn (r &Reader) extract_to_writer(i int, dst &io.Writer) !u64 {
	e :: r.entry(i)!
	if !e.method.is_readable() {
		return error('lha: can not unpack entry "${e.name}" using method ${e.method.name()}'@error, code: c_err_unsupported)
	}
	if e.method == .lhd {
		return u64(0)
	}

	got := u16(0)
	produced := u64(0)
	if e.method.is_stored() {
		if e.compressed_size != e.uncompressed_size {
			return error('lha: (stored) entry "${e.name}" byte size mismatch: ${e.compressed_size} compressed and ${e.uncompressed_size} uncompressed'@error, code: c_err_bad_format)
		}
		got = r.copy_stored(e.data_offset, e.compressed_size, dst, e, i)!
		produced = e.compressed_size
	} else {
		d :: r.decoder(dst)!
		d.reset(e.data_offset, e.compressed_size, e.uncompressed_size, e.method)!
		d.label(e.name, i, r.entries.len)
		d.run()!
		got = d.crc16()
		produced = d.bytes_out()
	}

	if produced != e.uncompressed_size {
		return error('lha: entry "${e.name}" unpacked to ${produced} bytes, but header says ${e.uncompressed_size}'@error, code: c_err_bad_format)
	}
	if r.opts.verify_crc && e.has_crc && got != e.crc {
		return error('lha: entry "${e.name}" failed CRC-16 checks (got ${got.hex()}, expected ${e.crc.hex()})'@error, code: c_err_checksum)
	}
	return produced
}

// extract_to_bytes returns the decompressed contents of entry `i`.
// NOTE: the returned array is allocated via `r`'s allocator and should be freed by the caller...
pub fn (r &Reader) extract_to_bytes(i int) ![]u8 {
	e :: r.entry(i)!
	if e.uncompressed_size > u64(0x7FFFFFFF) {
		return error('lha: entry "${e.name}" is ${e.uncompressed_size} bytes too large. Extract it to file or a writer instead'@error, code: c_err_unsupported)
	}
	dst :: io.new_writer_to_memory(e.uncompressed_size, r.allocator)!
	defer {
		dst.free()
	}
	r.extract_to_writer(i, dst)!
	return writer_take(dst, r.allocator)
}

// extract_to_file writes the decompressed contents of entry `i` to `path`.
//
// extract_to_file returns the number of bytes written to `path`.
// NOTE: any existing file at `path` will be overwritten
pub fn (r &Reader) extract_to_file(i int, path string) !u64 {
	dst :: io.new_writer_to_file(path, r.allocator)!
	defer {
		dst.free()
	}
	n :: r.extract_to_writer(i, dst)!
	dst.close()!
	return n
}

// test_entry unpacks entry `i` and discards the result (CRC-16 is checked).
pub fn (r &Reader) test_entry(i int) ! {
	r.extract_to_writer(i, nil)!
	return
}

// test_all unpacks and checks every entry in the archive.
pub fn (r &Reader) test_all() ! {
	for i in 0..r.entries.len {
		if r.entries[i].is_dir {
			continue
		}
		r.test_entry(i)!
	}
	return
}

// is_safe_path returns `true` if `name` can be used as output directory.
pub fn is_safe_path(name string) bool {
	n :: int(name.len)
	if n == 0 {
		return false
	}
	p :: &u8(name.str)
	if p[0] == c_slash || p[0] == c_backslash {
		return false
	}
	// A Windows drive prefix (e.g. `C:\`) or Amiga volume prefix (e.g. `DH0:`)
	for i in 0..n {
		if p[i] == c_colon {
			return false
		}
		if p[i] == c_slash {
			break
		}
	}
	i := 0
	for i < n {
		j := i
		for j < n && p[j] != c_slash && p[j] != c_backslash {
			j++
		}
		if j - i == 2 && p[i] == c_dot && p[i + 1] == c_dot {
			return false
		}
		i = j + 1
	}
	return true
}

// extract_all write all entries into `dir`.
pub fn (r &Reader) extract_all(dir string) !int {
	written := 0
	for i in 0..r.entries.len {
		e :: r.entries[i]
		if !is_safe_path(e.name) {
			return error('lha: entry "${e.name}" was not extracted due to being an unsafe path'@error, code: c_err_unsupported)
		}
		if r.extract_one(i, e, dir)! {
			written++
		}
	}
	return written
}

// extract_one writes entry `i` into `dir` and returns `true` if a file was written.
fn (r &Reader) extract_one(i int, e Entry, dir string) !bool {
	target :: member.join(dir, e.name, r.allocator)
	defer {
		r.allocator.free(target.str)
	}
	if e.is_dir {
		os.mkdir_all(target, allocator: r.allocator) or {
			return error('lha: failed creating directory for entry "${e.name}": ${err.msg()}'@error, code: c_err_io)
		}
		return false
	}
	parent :: member.parent(target, r.allocator)
	defer {
		r.allocator.free(parent.str)
	}
	if parent.len > u32(0) {
		os.mkdir_all(parent, allocator: r.allocator) or {
			return error('lha: failed creating directory for entry "${e.name}": ${err.msg()}'@error, code: c_err_io)
		}
	}
	r.extract_to_file(i, target)!
	return true
}
