// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import encoding.binary
$import io

$import mem
$import hash.crc

c_dos_epoch_date :: u16((1 << 5) | 1)

c_store_threshold :: 32

c_hdr_scratch :: c_central_header_size + 3 * 65536 + 256

// EntryOptions configures a single entry being added.
//
// ```w
// w.add_bytes('notes.txt', data)!
// w.add_bytes('raw.bin', data, method: .stored)!
// ```
@[params]
pub struct EntryOptions {
	method    Method = .deflate
	level     int = -1 // -1 keep writer's level
	dos_time  u16
	dos_date  u16 = c_dos_epoch_date
	comment   string
	unix_mode u32 = 0 // 0 = 0644 for files / 0755 for directories
	utf8      bool = true // UTF-8 name flag (bit 11)
}

// "Central Directory Entry"
struct CdEntry {
	name     string
	comment  string
	method   u16
	flags    u16
	crc      u32
	csize    u64
	usize    u64
	offset   u64
	dos_time u16
	dos_date u16
	made_by  u16
	needed   u16
	external u32
}

pub struct Writer {
	dst       &io.Writer
	entries   []CdEntry
	comment   string
	hdr       &u8 // header buffer
	def       &Deflater
	opts      Options
	closed    bool

	allocator mem.Allocator
}

fn take_writer(dst &io.Writer, opts Options) !&Writer {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	hdr := &u8(alloc.alloc(u64(c_hdr_scratch)))
	if hdr == nil {
		return error('zip: cannot allocate the header buffer', code: c_err_io)
	}
	return &Writer{
		dst:        dst
		entries:    []CdEntry{@allocator: alloc}
		comment:    str_empty(alloc)
		hdr:        hdr
		def:        nil
		opts:       opts
		closed:     false
		allocator:  alloc
		@allocator: alloc
	}
}

// new_file_writer starts a new archive at `path`, replacing anything already there.
pub fn new_file_writer(path string, opts Options) !&Writer {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	dst :: io.new_writer_to_file(path, alloc)!
	return take_writer(dst, opts)!
}

// new_memory_writer starts a new archive in memory.
// pass `0` as `cap` to grow on demand. Use `bytes()` (after `finish()`) to get at the result and `free()` to release.
pub fn new_memory_writer(cap u64, opts Options) !&Writer {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	dst :: io.new_writer_to_memory(cap, alloc)!
	return take_writer(dst, opts)!
}

// set_comment sets the archive level comment.
pub fn (w &Writer) set_comment(s string) ! {
	if s.len > u32(c_max_comment_size) {
		return error('zip: the archive comment is ${s.len} bytes, the format allows at most ${c_max_comment_size}'@error, code: c_err_unsupported)
	}
	if w.comment.str != nil {
		w.allocator.free(w.comment.str)
	}
	w.comment = str_from(&u8(s.str), int(s.len), w.allocator)
	return
}

// len returns how many entries have been added so far.
pub fn (w &Writer) len() int {
	return w.entries.len
}

// size returns the number of bytes written to the archive so far.
pub fn (w &Writer) size() u64 {
	return w.dst.size()
}

// bytes returns a view of an in-memory archive. Only valid after `finish()`.
// NOTE: the bytes returned is internal memory to the writer
pub fn (w &Writer) bytes() []u8 {
	return w.dst.bytes()
}

// free releases the writer, its entry list and the dst.
pub fn (w &Writer) free() {
	for i in 0..w.entries.len {
		e :: w.entries[i]
		if e.name.str != nil {
			w.allocator.free(e.name.str)
		}
		if e.comment.str != nil {
			w.allocator.free(e.comment.str)
		}
	}
	w.entries.free()
	if w.comment.str != nil {
		w.allocator.free(w.comment.str)
	}
	w.comment = str_nil()
	if w.hdr != nil {
		w.allocator.free(w.hdr)
		w.hdr = nil
	}
	if w.def != nil {
		w.def.free()
		w.def = nil
	}
	if w.dst != nil {
		w.dst.free()
		w.dst = nil
	}
	w.allocator.free(w)
}

// deflater returns the writer's cached compressor, creating it on first use.
fn (w &Writer) deflater(level int) !&Deflater {
	if w.def != nil && w.def.level == level {
		return w.def
	}
	if w.def != nil {
		w.def.free()
		w.def = nil
	}
	o := w.opts
	o.level = level
	w.def = new_deflater(w.dst, o)!
	return w.def
}

// copy_stored streams `n` bytes from `src` into the writer as-is returning CRC-32.
fn (w &Writer) copy_stored(src &io.Reader, at u64, n u64, name string, index int) !u32 {
	chunk :: w.opts.chunk()
	buf := &u8(w.allocator.alloc(u64(chunk)))
	if buf == nil {
		return error('zip: cannot allocate a ${chunk} byte copy buffer'@error, code: c_err_io)
	}
	defer {
		w.allocator.free(buf)
	}
	sum := crc.crc32_begin()
	left := n
	off := at
	for left > u64(0) {
		want := chunk
		if u64(want) > left {
			want = int(left)
		}
		src.read_at(off, buf, want)!
		sum = crc.crc32_update(sum, buf, want)
		w.dst.write(buf, want)!
		off = off + u64(want)
		left = left - u64(want)
		if w.opts.on_progress != nil {
			ok :: w.opts.on_progress(Progress{
				op:          .add
				entry_index: index
				entry_count: 0
				entry_name:  name
				entry_done:  n - left
				entry_total: n
				total_done:  n - left
				total_total: n
			}, w.opts.user_data)
			if !ok {
				return error('zip: cancelled while storing "${name}"'@error, code: c_err_cancelled)
			}
		}
	}
	return crc.crc32_end(sum)
}

// c_zip64_margin is the slack left while deciding whether a *local* header needs ZIP64 sizes.
c_zip64_margin :: u64(1) << 20

// zip64_for decides whether an entry of `size` bytes at `offset` needs ZIP64 fields.
fn (w &Writer) zip64_for(size u64, offset u64) bool {
	if w.opts.zip64 == .always {
		return true
	}
	if w.opts.zip64 == .never {
		return false
	}
	return size >= c_zip64_threshold || offset >= c_zip64_threshold
}

// zip64_local decides whether the local header of an entry of `size` bytes needs ZIP64 sizes.
fn (w &Writer) zip64_local(size u64) bool {
	if w.opts.zip64 == .always {
		return true
	}
	if w.opts.zip64 == .never {
		return false
	}
	return size >= c_zip64_threshold - c_zip64_margin
}

// add_reader appends `len` bytes at `at` of `src` as an entry named `name`.
pub fn (w &Writer) add_reader(name string, src &io.Reader, at u64, len u64, eo EntryOptions) ! {
	if w.closed {
		return error('zip: the archive has already been finished', code: c_err_generic)
	}
	if name.len == u32(0) {
		return error('zip: an entry name cannot be empty', code: c_err_unsupported)
	}
	if name.len > u32(c_max_name_size) {
		return error('zip: entry name "${name}" is ${name.len} bytes, the format allows at most ${c_max_name_size}'@error, code: c_err_unsupported)
	}
	if eo.comment.len > u32(c_max_comment_size) {
		return error('zip: the comment on "${name}" is ${eo.comment.len} bytes, the format allows at most ${c_max_comment_size}'@error, code: c_err_unsupported)
	}
	if eo.method != .stored && eo.method != .deflate {
		return error('zip: this module can only write "stored" and "deflate", not ${eo.method.name()}'@error, code: c_err_unsupported)
	}

	level := if eo.level >= 0 { eo.level } else { w.opts.level }
	if level < 0 {
		level = 0
	}
	if level > 9 {
		level = 9
	}
	// Very small entries are stored (Huffman header is more expensive here than than the bytes it would save)
	method := if eo.method == .stored || level == 0 || len < u64(c_store_threshold) {
		u16(0)
	} else {
		u16(8)
	}

	nlen :: int(name.len)
	is_dir :: nlen > 0 && (&u8(name.str))[nlen - 1] == c_slash
	offset :: w.dst.tell()
	if w.opts.zip64 == .never {
		if offset >= c_zip64_threshold {
			return error('zip: the archive has passed 4 GiB but ZIP64 is disabled', code: c_err_unsupported)
		}
		if len >= c_zip64_threshold - c_zip64_margin {
			return error('zip: entry "${name}" is ${len} bytes, which needs ZIP64, but ZIP64 is disabled'@error, code: c_err_unsupported)
		}
	}
	local_z64 :: w.zip64_local(len)

	flags := u16(0)
	if eo.utf8 {
		flags = flags | c_flag_utf8
	}
	needed := if local_z64 { c_version_zip64 } else { c_version_default }

	// local file header, with placeholder CRC and sizes.
	p :: w.hdr
	extra_len := if local_z64 { c_extra_header_size + 16 } else { 0 }
	binary.write_le_u32_ptr(p, 0, c_sig_local)
	binary.write_le_u16_ptr(p, 4, needed)
	binary.write_le_u16_ptr(p, 6, flags)
	binary.write_le_u16_ptr(p, 8, method)
	binary.write_le_u16_ptr(p, 10, eo.dos_time)
	binary.write_le_u16_ptr(p, 12, eo.dos_date)
	binary.write_le_u32_ptr(p, 14, u32(0)) // CRC-32, patched below
	binary.write_le_u32_ptr(p, 18, if local_z64 { c_u32_max } else { u32(0) }) // compressed size
	binary.write_le_u32_ptr(p, 22, if local_z64 { c_u32_max } else { u32(0) }) // uncompressed size
	binary.write_le_u16_ptr(p, 26, u16(nlen))
	binary.write_le_u16_ptr(p, 28, u16(extra_len))
	mem.memcpy(p + c_local_header_size, name.str, isize(nlen))
	if local_z64 {
		x :: c_local_header_size + nlen
		binary.write_le_u16_ptr(p, x, c_extra_zip64)
		binary.write_le_u16_ptr(p, x + 2, u16(16))
		binary.write_le_u64_ptr(p, x + 4, u64(0)) // original size, patched below
		binary.write_le_u64_ptr(p, x + 12, u64(0)) // compressed size, patched below
	}
	w.dst.write(p, c_local_header_size + nlen + extra_len)!

	// entry data
	data_at :: w.dst.tell()
	sum := u32(0)
	csize := u64(0)
	index :: w.entries.len
	if method == u16(0) {
		sum = w.copy_stored(src, at, len, name, index)!
		csize = len
	} else {
		d :: w.deflater(level)!
		d.reset(src, at, len)
		d.label(name, index, 0)
		d.run()!
		sum = d.crc32()
		csize = d.bytes_out()
		if csize >= len {
			// Compression made it bigger, which happens with already compressed input. (Rewind and store it instead)
			w.dst.truncate(data_at)!
			sum = w.copy_stored(src, at, len, name, index)!
			csize = len
			method = u16(0)
			binary.write_le_u16_ptr(p, 8, method)
			w.dst.write_at(offset + u64(8), p + 8, 2)!
		}
	}

	// patch the local header (real values should be known at this point)
	binary.write_le_u32_ptr(p, 0, sum)
	w.dst.write_at(offset + u64(14), p, 4)!
	if local_z64 {
		binary.write_le_u64_ptr(p, 0, len)
		binary.write_le_u64_ptr(p, 8, csize)
		w.dst.write_at(offset + u64(c_local_header_size + nlen + c_extra_header_size), p, 16)!
	} else {
		binary.write_le_u32_ptr(p, 0, u32(csize))
		binary.write_le_u32_ptr(p, 4, u32(len))
		w.dst.write_at(offset + u64(18), p, 8)!
	}

	mode := eo.unix_mode
	if mode == u32(0) {
		mode = if is_dir { c_unix_mode_dir } else { c_unix_mode_file }
	}
	external := mode << c_unix_mode_shift
	if is_dir {
		external = external | c_dos_attr_directory
	}

	w.entries << CdEntry{
		name:     str_from(&u8(name.str), nlen, w.allocator)
		comment:  str_from(&u8(eo.comment.str), int(eo.comment.len), w.allocator)
		method:   method
		flags:    flags
		crc:      sum
		csize:    csize
		usize:    len
		offset:   offset
		dos_time: eo.dos_time
		dos_date: eo.dos_date
		made_by:  c_made_by_unix | needed
		needed:   needed
		external: external
	}
	return
}

// add_memory appends the `n` bytes at `p` as an entry named `name`.
pub fn (w &Writer) add_memory(name string, p &u8, n u64, eo EntryOptions) ! {
	src :: io.new_reader_from_memory(p, n, w.allocator)!
	w.add_reader(name, src, u64(0), n, eo) or {
		src.free()
		return err
	}
	src.free()
	return
}

// add_bytes appends `data` as an entry named `name`.
pub fn (w &Writer) add_bytes(name string, data []u8, eo EntryOptions) ! {
	if data.len == 0 {
		w.add_memory(name, nil, u64(0), eo)!
		return
	}
	w.add_memory(name, &u8(data.data), u64(data.len), eo)!
	return
}

// add_string appends `text` as an entry named `name`.
pub fn (w &Writer) add_string(name string, text string, eo EntryOptions) ! {
	w.add_memory(name, &u8(text.str), u64(text.len), eo)!
	return
}

// add_file appends the contents of the file at `path` as an entry named `name`.
// Use streaming so big, multi gigabyte, files costs ~the same as small ones.
pub fn (w &Writer) add_file(name string, path string, eo EntryOptions) ! {
	src :: io.new_reader_from_file(path, w.allocator)!
	n :: src.size()
	w.add_reader(name, src, u64(0), n, eo) or {
		src.free()
		return err
	}
	src.free()
	return
}

// add_dir appends a directory entry.
//
// `/` is appended to `name` if it does not already end in one, which is how ZIP marks a directory.
pub fn (w &Writer) add_dir(name string, eo EntryOptions) ! {
	nlen :: int(name.len)
	if nlen == 0 {
		return error('zip: a directory entry name cannot be empty', code: c_err_unsupported)
	}
	if (&u8(name.str))[nlen - 1] == c_slash {
		w.add_memory(name, nil, u64(0), EntryOptions{...eo, method: .stored})!
		return
	}
	buf := &u8(w.allocator.alloc(u64(nlen + 2)))
	mem.memcpy(buf, name.str, isize(nlen))
	buf[nlen] = c_slash
	buf[nlen + 1] = 0
	slashed :string: string{
		str: buf
		len: u32(nlen + 1)
	}
	w.add_memory(slashed, nil, u64(0), EntryOptions{...eo, method: .stored}) or {
		w.allocator.free(buf)
		return err
	}
	w.allocator.free(buf)
	return
}

// write_central writes one central-directory record and returns its length.
fn (w &Writer) write_central(e CdEntry) !int {
	p :: w.hdr
	nlen :: int(e.name.len)
	clen :: int(e.comment.len)

	// The ZIP64 extra field only has members whose 32 bit slot is overflowed
	need_usize :: e.usize >= c_zip64_threshold
	need_csize :: e.csize >= c_zip64_threshold
	need_off :: e.offset >= c_zip64_threshold
	xlen := 0
	if need_usize || need_csize || need_off {
		xlen = c_extra_header_size
		if need_usize {
			xlen = xlen + 8
		}
		if need_csize {
			xlen = xlen + 8
		}
		if need_off {
			xlen = xlen + 8
		}
	}

	binary.write_le_u32_ptr(p, 0, c_sig_central)
	binary.write_le_u16_ptr(p, 4, e.made_by)
	binary.write_le_u16_ptr(p, 6, if xlen > 0 { c_version_zip64 } else { e.needed })
	binary.write_le_u16_ptr(p, 8, e.flags)
	binary.write_le_u16_ptr(p, 10, e.method)
	binary.write_le_u16_ptr(p, 12, e.dos_time)
	binary.write_le_u16_ptr(p, 14, e.dos_date)
	binary.write_le_u32_ptr(p, 16, e.crc)
	binary.write_le_u32_ptr(p, 20, if need_csize { c_u32_max } else { u32(e.csize) })
	binary.write_le_u32_ptr(p, 24, if need_usize { c_u32_max } else { u32(e.usize) })
	binary.write_le_u16_ptr(p, 28, u16(nlen))
	binary.write_le_u16_ptr(p, 30, u16(xlen))
	binary.write_le_u16_ptr(p, 32, u16(clen))
	binary.write_le_u16_ptr(p, 34, u16(0)) // disk number start
	binary.write_le_u16_ptr(p, 36, u16(0)) // internal attributes
	binary.write_le_u32_ptr(p, 38, e.external)
	binary.write_le_u32_ptr(p, 42, if need_off { c_u32_max } else { u32(e.offset) })
	mem.memcpy(p + c_central_header_size, e.name.str, isize(nlen))
	at := c_central_header_size + nlen
	if xlen > 0 {
		binary.write_le_u16_ptr(p, at, c_extra_zip64)
		binary.write_le_u16_ptr(p, at + 2, u16(xlen - c_extra_header_size))
		o := at + c_extra_header_size
		if need_usize {
			binary.write_le_u64_ptr(p, o, e.usize)
			o = o + 8
		}
		if need_csize {
			binary.write_le_u64_ptr(p, o, e.csize)
			o = o + 8
		}
		if need_off {
			binary.write_le_u64_ptr(p, o, e.offset)
		}
		at = at + xlen
	}
	if clen > 0 {
		mem.memcpy(p + at, e.comment.str, isize(clen))
		at = at + clen
	}
	w.dst.write(p, at)!
	return at
}

// finish writes the central directory and the end-of-central directory records.
//
// After `finish()` is called, the archive is complete. So writer accepts no further entries.
// finish returns the total size of the archive in bytes.
pub fn (w &Writer) finish() !u64 {
	if w.closed {
		return error('zip: the archive has already been finished', code: c_err_generic)
	}
	cd_at :: w.dst.tell()
	cd_size := u64(0)
	for i in 0..w.entries.len {
		n :: w.write_central(w.entries[i])!
		cd_size = cd_size + u64(n)
		if w.opts.on_progress != nil {
			ok :: w.opts.on_progress(Progress{
				op:          .finalize
				entry_index: i
				entry_count: w.entries.len
				entry_name:  w.entries[i].name
				entry_done:  u64(i + 1)
				entry_total: u64(w.entries.len)
				total_done:  u64(i + 1)
				total_total: u64(w.entries.len)
			}, w.opts.user_data)
			if !ok {
				return error('zip: cancelled while writing the central directory', code: c_err_cancelled)
			}
		}
	}

	count :: u64(w.entries.len)
	need_z64 := w.opts.zip64 == .always
	if w.opts.zip64 != .never {
		if count > u64(c_u16_max) || cd_size >= c_zip64_threshold || cd_at >= c_zip64_threshold {
			need_z64 = true
		}
	} else if count > u64(c_u16_max) || cd_size >= c_zip64_threshold || cd_at >= c_zip64_threshold {
		return error('zip: the archive needs ZIP64 records but ZIP64 is disabled', code: c_err_unsupported)
	}

	p :: w.hdr
	if need_z64 {
		// ZIP64 end-of-central directory record + the locator
		binary.write_le_u32_ptr(p, 0, c_sig_zip64_eocd)
		binary.write_le_u64_ptr(p, 4, u64(c_zip64_eocd_size - 12)) // size of the rest of this record
		binary.write_le_u16_ptr(p, 12, c_made_by_unix | c_version_zip64)
		binary.write_le_u16_ptr(p, 14, c_version_zip64)
		binary.write_le_u32_ptr(p, 16, u32(0)) // this disk
		binary.write_le_u32_ptr(p, 20, u32(0)) // disk with the central directory
		binary.write_le_u64_ptr(p, 24, count) // entries on this disk
		binary.write_le_u64_ptr(p, 32, count) // entries in total
		binary.write_le_u64_ptr(p, 40, cd_size)
		binary.write_le_u64_ptr(p, 48, cd_at)
		w.dst.write(p, c_zip64_eocd_size)!

		z64_at :: cd_at + cd_size
		binary.write_le_u32_ptr(p, 0, c_sig_zip64_locator)
		binary.write_le_u32_ptr(p, 4, u32(0)) // disk with the ZIP64 end-of-central directory
		binary.write_le_u64_ptr(p, 8, z64_at)
		binary.write_le_u32_ptr(p, 16, u32(1)) // total number of disks
		w.dst.write(p, c_zip64_locator_size)!
	}

	clen :: int(w.comment.len)
	binary.write_le_u32_ptr(p, 0, c_sig_eocd)
	binary.write_le_u16_ptr(p, 4, u16(0))
	binary.write_le_u16_ptr(p, 6, u16(0))
	binary.write_le_u16_ptr(p, 8, if count > u64(c_u16_max) { c_u16_max } else { u16(count) })
	binary.write_le_u16_ptr(p, 10, if count > u64(c_u16_max) { c_u16_max } else { u16(count) })
	binary.write_le_u32_ptr(p, 12, if cd_size >= c_zip64_threshold { c_u32_max } else { u32(cd_size) })
	binary.write_le_u32_ptr(p, 16, if cd_at >= c_zip64_threshold { c_u32_max } else { u32(cd_at) })
	binary.write_le_u16_ptr(p, 20, u16(clen))
	if clen > 0 {
		mem.memcpy(p + c_eocd_size, w.comment.str, isize(clen))
	}
	w.dst.write(p, c_eocd_size + clen)!

	w.dst.flush()!
	w.closed = true
	return w.dst.size()
}

// close finishes the archive (even if it has not been finished), then closes the underlying stream.
pub fn (w &Writer) close() ! {
	if !w.closed {
		w.finish()!
	}
	w.dst.close()!
	return
}
