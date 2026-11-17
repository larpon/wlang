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
	align     int = -1 // data alignment if stored, `-1` keeps writer's `align` (`align_so` for `.so`), `0` for none
}

// CopyOptions configures an entry being copied from a `Reader`.
@[params]
pub struct CopyOptions {
	name  string // name of new entry, empty = use name of source entry
	align int = -1 // data alignment, like `EntryOptions.align`
}

struct LocalHeader {
	name     string
	method   u16
	flags    u16
	needed   u16
	dos_time u16
	dos_date u16
	crc      u32
	csize    u64
	usize    u64
	is_zip64 bool
	align    u64 // data alignment, `0` or `1` for none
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
	hdr :: &u8(alloc.alloc(u64(c_hdr_scratch)))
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
	chunk :: w.opts.effective_chunk_size()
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

fn (w &Writer) zip64_for(size u64, offset u64) bool {
	if w.opts.zip64 == .always {
		return true
	}
	if w.opts.zip64 == .never {
		return false
	}
	return size >= c_zip64_threshold || offset >= c_zip64_threshold
}

fn (w &Writer) zip64_local(size u64) bool {
	if w.opts.zip64 == .always {
		return true
	}
	if w.opts.zip64 == .never {
		return false
	}
	return size >= c_zip64_threshold - c_zip64_margin
}

// alignment_of returns the data alignment of a stored entry `name` with entry option `align`.
fn (w &Writer) alignment_of(name string, align int) !u64 {
	value := align
	if value < 0 {
		value = w.opts.align
		if w.opts.align_so > 0 && name.ends_with('.so') {
			value = w.opts.align_so
		}
	}
	if value < 0 || value > c_align_max {
		return error('zip: the data alignment of "${name}" is ${value}, it must be 0..${c_align_max}'@error, code: c_err_unsupported)
	}
	return u64(value)
}

// write_local_header writes local file header `h` at current position and returns offset of the entry data.
fn (w &Writer) write_local_header(h LocalHeader) !u64 {
	p :: w.hdr
	offset :: w.dst.tell()
	nlen :: int(h.name.len)
	zip64_len :: if h.is_zip64 { c_extra_header_size + 16 } else { 0 }
	align_len := 0
	if h.align > u64(1) && h.method == u16(0) {
		unpadded :: offset + u64(c_local_header_size + nlen + zip64_len + c_extra_android_align_size)
		align_len = c_extra_android_align_size + int((h.align - unpadded % h.align) % h.align)
	}
	binary.write_le_u32_ptr(p, 0, c_sig_local)
	binary.write_le_u16_ptr(p, 4, h.needed)
	binary.write_le_u16_ptr(p, 6, h.flags)
	binary.write_le_u16_ptr(p, 8, h.method)
	binary.write_le_u16_ptr(p, 10, h.dos_time)
	binary.write_le_u16_ptr(p, 12, h.dos_date)
	binary.write_le_u32_ptr(p, 14, h.crc)
	binary.write_le_u32_ptr(p, 18, if h.is_zip64 { c_u32_max } else { u32(h.csize) })
	binary.write_le_u32_ptr(p, 22, if h.is_zip64 { c_u32_max } else { u32(h.usize) })
	binary.write_le_u16_ptr(p, 26, u16(nlen))
	binary.write_le_u16_ptr(p, 28, u16(zip64_len + align_len))
	mem.memcpy(p + c_local_header_size, h.name.str, isize(nlen))
	x := c_local_header_size + nlen
	if h.is_zip64 {
		binary.write_le_u16_ptr(p, x, c_extra_zip64)
		binary.write_le_u16_ptr(p, x + 2, u16(16))
		binary.write_le_u64_ptr(p, x + 4, h.usize)
		binary.write_le_u64_ptr(p, x + 12, h.csize)
		x = x + zip64_len
	}
	if align_len > 0 {
		binary.write_le_u16_ptr(p, x, c_extra_android_align)
		binary.write_le_u16_ptr(p, x + 2, u16(align_len - c_extra_header_size))
		binary.write_le_u16_ptr(p, x + 4, u16(h.align))
		mem.memset(p + (x + c_extra_android_align_size), 0, isize(align_len - c_extra_android_align_size))
		x = x + align_len
	}
	w.dst.write(p, x)!
	return offset + u64(x)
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

	is_dir :: name.ends_with('/')
	align :: w.alignment_of(name, eo.align)!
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
	header := LocalHeader{
		name:     name
		method:   method
		flags:    flags
		needed:   needed
		dos_time: eo.dos_time
		dos_date: eo.dos_date
		is_zip64: local_z64
		align:    align
	}
	w.write_local_header(header)!

	// entry data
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
			// header is written again so alignment padding of stored entry is different
			w.dst.truncate(offset)!
			method = u16(0)
			header.method = method
			w.write_local_header(header)!
			sum = w.copy_stored(src, at, len, name, index)!
			csize = len
		}
	}
	nlen :: int(name.len)
	p :: w.hdr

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

// add_memory adds `n` bytes at `p` as an entry named `name`.
pub fn (w &Writer) add_memory(name string, p &u8, n u64, eo EntryOptions) ! {
	src :: io.new_reader_from_memory(p, n, w.allocator)!
	w.add_reader(name, src, u64(0), n, eo) or {
		src.free()
		return err
	}
	src.free()
	return
}

// add_bytes adds `data` as an entry named `name`.
pub fn (w &Writer) add_bytes(name string, data []u8, eo EntryOptions) ! {
	if data.len == 0 {
		w.add_memory(name, nil, u64(0), eo)!
		return
	}
	w.add_memory(name, &u8(data.data), u64(data.len), eo)!
	return
}

// add_string adds `text` as an entry named `name`.
pub fn (w &Writer) add_string(name string, text string, eo EntryOptions) ! {
	w.add_memory(name, &u8(text.str), u64(text.len), eo)!
	return
}

// add_file adds contents of file at `path` as an entry named `name`.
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

// copy_entry adds entry `index` of `r` with its compressed data, CRC-32, sizes, times and attributes unchanged.
// NOTE: data is not inflated or deflated but alignment of any stored entry will change
pub fn (w &Writer) copy_entry(r &Reader, index int, co CopyOptions) ! {
	if w.closed {
		return error('zip: the archive has already been finished', code: c_err_generic)
	}
	e :: r.entry(index)!
	if e.is_encrypted {
		return error('zip: entry "${e.name}" is encrypted, which this module cannot copy'@error, code: c_err_unsupported)
	}
	name :: if co.name.len > u32(0) { co.name } else { e.name }
	if name.len > u32(c_max_name_size) {
		return error('zip: entry name "${name}" is ${name.len} bytes, the format allows at most ${c_max_name_size}'@error, code: c_err_unsupported)
	}
	data_at :: r.data_offset(e)!
	align :: w.alignment_of(name, co.align)!
	offset :: w.dst.tell()
	largest :: if e.compressed_size > e.uncompressed_size { e.compressed_size } else { e.uncompressed_size }
	if w.opts.zip64 == .never {
		if offset >= c_zip64_threshold {
			return error('zip: the archive has passed 4 GiB but ZIP64 is disabled', code: c_err_unsupported)
		}
		if largest >= c_zip64_threshold - c_zip64_margin {
			return error('zip: entry "${name}" is ${largest} bytes, which needs ZIP64, but ZIP64 is disabled'@error, code: c_err_unsupported)
		}
	}
	local_z64 :: w.zip64_local(largest)
	needed :: if local_z64 { c_version_zip64 } else { c_version_default }
	// the sizes and CRC-32 are known, so a data descriptor is never written
	flags :: e.flags & ~c_flag_data_descriptor
	w.write_local_header(LocalHeader{
		name:     name
		method:   e.method
		flags:    flags
		needed:   needed
		dos_time: e.dos_time
		dos_date: e.dos_date
		crc:      e.crc32
		csize:    e.compressed_size
		usize:    e.uncompressed_size
		is_zip64: local_z64
		align:    align
	})!
	sum :: w.copy_stored(r.src, data_at, e.compressed_size, name, w.entries.len)!
	if e.method == u16(0) && w.opts.verify_crc && sum != e.crc32 {
		return error('zip: CRC-32 mismatch in "${e.name}" while copying'@error, code: c_err_checksum)
	}
	w.entries << CdEntry{
		name:     str_from(&u8(name.str), int(name.len), w.allocator)
		comment:  str_from(&u8(e.comment.str), int(e.comment.len), w.allocator)
		method:   e.method
		flags:    flags
		crc:      e.crc32
		csize:    e.compressed_size
		usize:    e.uncompressed_size
		offset:   offset
		dos_time: e.dos_time
		dos_date: e.dos_date
		made_by:  (e.version_made_by & u16(0xFF00)) | needed
		needed:   needed
		external: e.external_attrs
	}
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
