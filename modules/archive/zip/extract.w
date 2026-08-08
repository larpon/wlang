// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import io

$import mem
$import hash.crc
$import os

// data_offset returns where `e`'s compressed bytes start.
fn (r &Reader) data_offset(e Entry) !u64 {
	hdr := &u8(r.allocator.alloc(u64(c_local_header_size)))
	if hdr == nil {
		return error('zip: cannot allocate a local header buffer', code: c_err_io)
	}
	defer {
		r.allocator.free(hdr)
	}
	r.src.read_at(e.local_offset, hdr, c_local_header_size)!
	if rd_u32(hdr, 0) != c_sig_local {
		return error('zip: entry "${e.name}" has no local file header at offset ${e.local_offset}'@error, code: c_err_bad_format)
	}
	nlen :: u64(rd_u16(hdr, 26))
	xlen :: u64(rd_u16(hdr, 28))
	at :: e.local_offset + u64(c_local_header_size) + nlen + xlen
	if at + e.compressed_size > r.src.size() {
		return error('zip: the data of entry "${e.name}" runs past the end of the archive'@error, code: c_err_bad_format)
	}
	return at
}

fn check_readable(e Entry) ! {
	if e.is_encrypted {
		return error('zip: entry "${e.name}" is encrypted, which this module cannot decrypt'@error, code: c_err_unsupported)
	}
	if e.method != u16(0) && e.method != u16(8) {
		return error('zip: entry "${e.name}" uses compression method ${e.method} (${method_name(e.method)}), only "stored" and "deflate" are supported'@error, code: c_err_unsupported)
	}
	return
}

// inflater returns reader's cached decompressor (it is created on first call)
fn (r &Reader) inflater(dst &io.Writer) !&Inflater {
	if r.inf == nil {
		r.inf = new_inflater(r.src, dst, r.opts)!
	} else {
		r.inf.retarget(dst)
	}
	return r.inf
}

// copy_stored copies `n` raw bytes from `at` to `dst`.
fn (r &Reader) copy_stored(at u64, n u64, dst &io.Writer, e Entry, index int) !u32 {
	chunk :: r.opts.chunk()
	buf := &u8(r.allocator.alloc(u64(chunk)))
	if buf == nil {
		return error('zip: cannot allocate a ${chunk} byte copy buffer'@error, code: c_err_io)
	}
	defer {
		r.allocator.free(buf)
	}
	sum := crc.crc32_begin()
	left := n
	off := at
	for left > u64(0) {
		want := chunk
		if u64(want) > left {
			want = int(left)
		}
		r.src.read_at(off, buf, want)!
		sum = crc.crc32_update(sum, buf, want)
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
				return error('zip: cancelled while extracting "${e.name}"'@error, code: c_err_cancelled)
			}
		}
	}
	return crc.crc32_end(sum)
}

// extract_to_writer writes the decompressed contents of entry `i` to `dst`.
//
// extract_to_writer returns the number of bytes written.
// Pass `nil` as `dst` to verify an entry without keeping the result.
pub fn (r &Reader) extract_to_writer(i int, dst &io.Writer) !u64 {
	e :: r.entry(i)!
	check_readable(e)!
	if e.is_dir && e.uncompressed_size == u64(0) {
		return u64(0)
	}
	at :: r.data_offset(e)!

	got_crc := u32(0)
	produced := u64(0)
	if e.method == u16(0) {
		if e.compressed_size != e.uncompressed_size {
			return error('zip: stored entry "${e.name}" declares ${e.compressed_size} compressed and ${e.uncompressed_size} uncompressed bytes'@error, code: c_err_bad_format)
		}
		got_crc = r.copy_stored(at, e.compressed_size, dst, e, i)!
		produced = e.compressed_size
	} else {
		z :: r.inflater(dst)!
		z.reset(at, e.compressed_size)
		z.label(e.name, i, r.entries.len)
		z.expect(e.uncompressed_size)
		z.run()!
		got_crc = z.crc32()
		produced = z.bytes_out()
	}

	if produced != e.uncompressed_size {
		return error('zip: entry "${e.name}" decompressed to ${produced} bytes but its header says ${e.uncompressed_size}'@error, code: c_err_bad_format)
	}
	if r.opts.verify_crc && got_crc != e.crc32 {
		return error('zip: entry "${e.name}" failed its CRC-32 check (got ${got_crc.hex()}, expected ${e.crc32.hex()})'@error, code: c_err_checksum)
	}
	return produced
}

// extract_to_bytes returns the decompressed contents of entry `i`.
// NOTE: the returned array is allocated via `r`'s allocator and should be freed by the caller...
pub fn (r &Reader) extract_to_bytes(i int) ![]u8 {
	e :: r.entry(i)!
	if e.uncompressed_size > u64(0x7FFFFFFF) {
		return error('zip: entry "${e.name}" is ${e.uncompressed_size} bytes, too large for a single array, extract it to a file or a writer instead'@error, code: c_err_unsupported)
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
// NOTE: any existing file at `path` will be overwritten.
pub fn (r &Reader) extract_to_file(i int, path string) !u64 {
	dst :: io.new_writer_to_file(path, r.allocator)!
	defer {
		dst.free()
	}
	n :: r.extract_to_writer(i, dst)!
	dst.close()!
	return n
}

// test_entry decompresses entry `i` and discards the result (CRC-32 is checked).
pub fn (r &Reader) test_entry(i int) ! {
	r.extract_to_writer(i, nil)!
	return
}

// test_all decompresses and checks every entry in the archive.
pub fn (r &Reader) test_all() ! {
	for i in 0..r.entries.len {
		e :: r.entries[i]
		if e.is_dir {
			continue
		}
		r.test_entry(i)!
	}
	return
}

c_slash :: u8(0x2F)
c_backslash :: u8(0x5C)
c_colon :: u8(0x3A)
c_dot :: u8(0x2E)

// is_safe_path reports whether `name` can be joined onto an output directory safely.
pub fn is_safe_path(name string) bool {
	n :: int(name.len)
	if n == 0 {
		return false
	}
	p :: &u8(name.str)
	if p[0] == c_slash || p[0] == c_backslash {
		return false
	}
	// A Windows drive prefix (e.g. `C:\`).
	if n >= 2 && p[1] == c_colon {
		return false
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

// parent_of returns the directory part of `path`, or an empty string if none.
fn parent_of(path string, a mem.Allocator) string {
	n :: int(path.len)
	p :: &u8(path.str)
	cut := -1
	for i in 0..n {
		if p[i] == c_slash || p[i] == c_backslash {
			cut = i
		}
	}
	if cut <= 0 {
		return str_empty(a)
	}
	return str_from(p, cut, a)
}

// join_path returns `dir + "/" + name`, allocated via `a`.
fn join_path(dir string, name string, a mem.Allocator) string {
	dn :: int(dir.len)
	nn :: int(name.len)
	// Do not double separator
	sep := 1
	if dn > 0 {
		last :: (&u8(dir.str))[dn - 1]
		if last == c_slash || last == c_backslash {
			sep = 0
		}
	}
	if dn == 0 {
		return str_from(&u8(name.str), nn, a)
	}
	total :: dn + sep + nn
	buf := &u8(a.alloc(u64(total + 1)))
	mem.memcpy(buf, dir.str, isize(dn))
	if sep == 1 {
		buf[dn] = c_slash
	}
	if nn > 0 {
		mem.memcpy(buf + (dn + sep), name.str, isize(nn))
	}
	buf[total] = 0
	return string{
		str: buf
		len: u32(total)
	}
}

// extract_all writes all entries into `dir`, creating subdirectories as needed.
pub fn (r &Reader) extract_all(dir string) !int {
	written := 0
	for i in 0..r.entries.len {
		e :: r.entries[i]
		if !is_safe_path(e.name) {
			return error('zip: entry "${e.name}" has an unsafe path and was not extracted'@error, code: c_err_unsupported)
		}
		if r.extract_one(i, e, dir)! {
			written++
		}
	}
	return written
}

// extract_one writes entry `i` into `dir` and returns `true` if a file was written.
fn (r &Reader) extract_one(i int, e Entry, dir string) !bool {
	target :: join_path(dir, e.name, r.allocator)
	defer {
		r.allocator.free(target.str)
	}
	if e.is_dir {
		os.mkdir_all(target, allocator: r.allocator) or {
			return error('zip: cannot create directory for entry "${e.name}": ${err.msg()}'@error, code: c_err_io)
		}
		return false
	}
	parent :: parent_of(target, r.allocator)
	defer {
		r.allocator.free(parent.str)
	}
	if parent.len > u32(0) {
		os.mkdir_all(parent, allocator: r.allocator) or {
			return error('zip: cannot create directory for entry "${e.name}": ${err.msg()}'@error, code: c_err_io)
		}
	}
	r.extract_to_file(i, target)!
	return true
}
