// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import encoding.binary
$import io

$import mem
$import time.dos
$import hash.crc

c_hdr_scratch :: 2 * c_max_name_size + 512

c_store_threshold :: 32

c_level01_max_header :: 255

// EntryOptions represents an entry being added.
//
// ```w
// w.add_bytes('notes.txt', data)!
// w.add_bytes('raw.bin', data, method: .lh0)!
// ```
@[params]
pub struct EntryOptions {
	method    Method = .unknown
	level     int = -1 // -1 keep writer level
	mtime     i64 // UNIX modification time
	os_id     u8 = c_os_unix
	unix_mode u16 // `0`. 0644 for files, 0755 for directories
	attribute u8 = c_attr_generic
	comment   string
}

pub struct Writer {
	dst       &io.Writer
	hdr       &u8 // header buffer
	enc       &Encoder
	count     int
	closed    bool
	opts      Options
	allocator mem.Allocator
}

fn take_writer(dst &io.Writer, opts Options) !&Writer {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	if opts.header_level < 0 || opts.header_level > 2 {
		return error('lha: unsupported header level ${opts.header_level}. Supported levels: 0, 1 or 2'@error, code: c_err_unsupported)
	}
	hdr := &u8(alloc.alloc(u64(c_hdr_scratch)))
	if hdr == nil {
		return error('lha: can not allocate header buffer', code: c_err_io)
	}
	return &Writer{
		dst:        dst
		hdr:        hdr
		enc:        nil
		count:      0
		closed:     false
		opts:       opts
		allocator:  alloc
		@allocator: alloc
	}
}

pub fn new_file_writer(path string, opts Options) !&Writer {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	dst :: io.new_writer_to_file(path, alloc)!
	return take_writer(dst, opts)!
}

// new_memory_writer starts a new archive in memory.
// NOTE: pass `0` as `cap` to grow on demand. Use `bytes()` (after `finish()`) to get at the result and `free()` to release.
pub fn new_memory_writer(cap u64, opts Options) !&Writer {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	dst :: io.new_writer_to_memory(cap, alloc)!
	return take_writer(dst, opts)!
}

// len returns the amount of written entries so far.
pub fn (w &Writer) len() int {
	return w.count
}

// size returns bytes written to the archive so far.
pub fn (w &Writer) size() u64 {
	return w.dst.size()
}

// bytes returns a view of `w`'s in-memory archive. Only valid/stable after `finish()` has been called.
// NOTE: the bytes returned is internal memory to the writer `w`
pub fn (w &Writer) bytes() []u8 {
	return w.dst.bytes()
}

pub fn (w &Writer) free() {
	if w.hdr != nil {
		w.allocator.free(w.hdr)
		w.hdr = nil
	}
	if w.enc != nil {
		w.enc.free()
		w.enc = nil
	}
	if w.dst != nil {
		w.dst.free()
		w.dst = nil
	}
	w.allocator.free(w)
}

fn (w &Writer) encoder(level int) !&Encoder {
	if w.enc != nil && w.enc.level == level {
		return w.enc
	}
	if w.enc != nil {
		w.enc.free()
		w.enc = nil
	}
	o := w.opts
	o.level = level
	w.enc = new_encoder(w.dst, o)!
	return w.enc
}

// copy_stored streams `n` bytes from `src` into the writer as-is returning the CRC-16.
fn (w &Writer) copy_stored(src &io.Reader, at u64, n u64, name string, index int) !u16 {
	chunk :: w.opts.chunk()
	buf := &u8(w.allocator.alloc(u64(chunk)))
	if buf == nil {
		return error('lha: failed allocating ${chunk} bytes for the copy buffer'@error, code: c_err_io)
	}
	defer {
		w.allocator.free(buf)
	}
	sum := crc.crc16_begin()
	left := n
	off := at
	for left > u64(0) {
		want := chunk
		if u64(want) > left {
			want = int(left)
		}
		src.read_at(off, buf, want)!
		sum = crc.crc16_update(sum, buf, want)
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
				return error('lha: cancel requested while storing "${name}"'@error, code: c_err_cancelled)
			}
		}
	}
	return crc.crc16_end(sum)
}

struct Out {
	name      string // already using `/` separators
	comment   string
	method    Method
	csize     u64
	usize     u64
	crc       u16
	mtime     i64
	os_id     u8
	attribute u8
	unix_mode u16
	level     int
	ext_total u64 // size of extended headers (level 1 seem be the size field?)
}

// put_name copies `name` at `i` (converting `/` to the internal format).
fn (w &Writer) put_name(i int, name string, n int) {
	p := w.hdr
	b :: &u8(name.str)
	for k in 0..n {
		p[i + k] = if b[k] == c_slash { c_path_sep } else { b[k] }
	}
}

fn split_dir(name string) int {
	n :: int(name.len)
	p :: &u8(name.str)
	cut := 0
	for i in 0..n {
		if p[i] == c_slash {
			cut = i + 1
		}
	}
	return cut
}

fn (w &Writer) build_header(o &Out) !int {
	p :: w.hdr
	nlen :: int(o.name.len)
	clen :: int(o.comment.len)
	if o.level == 2 {
		return w.build_header_level2(o, nlen, clen)!
	}
	base :: 25 + nlen + if o.level == 1 { 2 } else { 0 }
	if base - 2 > c_level01_max_header {
		return error('lha: "${o.name}" does not fit a header level ${o.level} header, use header level 2'@error, code: c_err_unsupported)
	}
	if o.level == 1 && clen > 0 {
		return error('lha: comments need extended headers, only supported for level 2'@error, code: c_err_unsupported)
	}
	wr_u8(p, 0, u8(base - 2))
	wr_u8(p, 1, u8(0)) // checksum
	mem.memcpy(p + 2, o.method.id().str, isize(c_method_len))
	binary.write_le_u32_ptr(p, 7, u32(o.csize + o.ext_total))
	binary.write_le_u32_ptr(p, 11, u32(o.usize))
	binary.write_le_u16_ptr(p, 15, dos.time_from_unix(o.mtime))
	binary.write_le_u16_ptr(p, 17, dos.date_from_unix(o.mtime))
	wr_u8(p, 19, o.attribute)
	wr_u8(p, 20, u8(o.level))
	wr_u8(p, 21, u8(nlen))
	w.put_name(22, o.name, nlen)
	binary.write_le_u16_ptr(p, 22 + nlen, o.crc)
	wr_u8(p, 24 + nlen, o.os_id)
	if o.level == 1 {
		binary.write_le_u16_ptr(p, 25 + nlen, u16(0)) // no extended headers
	}
	wr_u8(p, 1, header_checksum(p + 2, base - 2))
	return base
}

fn (w &Writer) build_header_level2(o &Out, nlen int, clen int) !int {
	p :: w.hdr
	dlen :: split_dir(o.name)
	blen :: nlen - dlen
	binary.write_le_u16_ptr(p, 0, u16(0)) // header size
	mem.memcpy(p + 2, o.method.id().str, isize(c_method_len))
	binary.write_le_u32_ptr(p, 7, u32(o.csize))
	binary.write_le_u32_ptr(p, 11, u32(o.usize))
	binary.write_le_u32_ptr(p, 15, u32(o.mtime))
	wr_u8(p, 19, o.attribute)
	wr_u8(p, 20, u8(2))
	binary.write_le_u16_ptr(p, 21, o.crc)
	wr_u8(p, 23, o.os_id)

	at := c_level2_first_ext
	binary.write_le_u16_ptr(p, at, u16(5))
	wr_u8(p, at + 2, c_ext_common)
	crc_at :: at + 3
	binary.write_le_u16_ptr(p, crc_at, u16(0))
	at = at + 5

	binary.write_le_u16_ptr(p, at, u16(blen + 3))
	wr_u8(p, at + 2, c_ext_filename)
	w.put_name(at + 3, string{
		str: o.name.str + dlen
		len: u32(blen)
	}, blen)
	at = at + blen + 3

	if dlen > 0 {
		binary.write_le_u16_ptr(p, at, u16(dlen + 3))
		wr_u8(p, at + 2, c_ext_dirname)
		w.put_name(at + 3, o.name, dlen)
		at = at + dlen + 3
	}
	if clen > 0 {
		binary.write_le_u16_ptr(p, at, u16(clen + 3))
		wr_u8(p, at + 2, c_ext_comment)
		mem.memcpy(p + (at + 3), o.comment.str, isize(clen))
		at = at + clen + 3
	}
	if o.unix_mode != u16(0) {
		binary.write_le_u16_ptr(p, at, u16(5))
		wr_u8(p, at + 2, c_ext_unix_perm)
		binary.write_le_u16_ptr(p, at + 3, o.unix_mode)
		at = at + 5
	}
	binary.write_le_u16_ptr(p, at, u16(0)) // end of extended headers
	at = at + 2

	// level 2 headers must not start with zero byte
	if (at & 0xFF) == 0 {
		wr_u8(p, at, u8(0))
		at++
	}
	if at > c_max_header_size {
		return error('lha: header for "${o.name}" is ${at} bytes which is more than header level 2 can contain'@error, code: c_err_unsupported)
	}
	binary.write_le_u16_ptr(p, 0, u16(at))
	binary.write_le_u16_ptr(p, crc_at, crc.crc16(p, at))
	return at
}

pub fn (w &Writer) add_reader(name string, src &io.Reader, at u64, len u64, eo EntryOptions) ! {
	if w.closed {
		return error('lha: archive has already been finished', code: c_err_generic)
	}
	nlen :: int(name.len)
	if nlen == 0 {
		return error('lha: entry name can not be empty', code: c_err_unsupported)
	}
	if nlen > c_max_name_size {
		return error('lha: entry name "${name}" is ${nlen} bytes, max write supported is ${c_max_name_size}'@error, code: c_err_unsupported)
	}
	if len > u64(0xFFFFFFFF) {
		return error('lha: entry "${name}" is ${len} bytes. Which is unsupported for 32 bit size format constraint'@error, code: c_err_unsupported)
	}
	level := if eo.level >= 0 { eo.level } else { w.opts.header_level }
	if level < 0 || level > 2 {
		return error('lha: only header level 0, 1 or 2 is supported, not ${level}'@error, code: c_err_unsupported)
	}
	method := if eo.method == .unknown { w.opts.method } else { eo.method }
	if !method.is_writable() {
		return error('lha: unsupported pack method "${method.name()}"'@error, code: c_err_unsupported)
	}
	pack_level := w.opts.level
	if pack_level < 0 {
		pack_level = 0
	}
	if pack_level > 9 {
		pack_level = 9
	}
	// Very small entries is stored with no compression
	if method != .lhd && (pack_level == 0 || len < u64(c_store_threshold)) {
		method = .lh0
	}

	o := Out{
		name:      name
		comment:   eo.comment
		method:    method
		csize:     u64(0)
		usize:     len
		crc:       u16(0)
		mtime:     eo.mtime
		os_id:     eo.os_id
		attribute: eo.attribute
		unix_mode: eo.unix_mode
		level:     level
		ext_total: u64(0)
	}
	offset :: w.dst.tell()
	hlen :: w.build_header(&o)!
	w.dst.write(w.hdr, hlen)!

	data_at :: w.dst.tell()
	index :: w.count
	if method == .lhd {
		o.csize = u64(0)
		o.usize = u64(0)
		o.crc = u16(0)
	} else if method.is_stored() {
		o.crc = w.copy_stored(src, at, len, name, index)!
		o.csize = len
	} else {
		e :: w.encoder(pack_level)!
		e.reset(src, at, len, method)!
		e.label(name, index, 0)
		e.run()!
		o.crc = e.crc16()
		o.csize = e.bytes_out()
		if o.csize >= len {
			// Whoops. Packing made it bigger (happens with already packed input). Rewind and store it uncompressed
			w.dst.truncate(data_at)!
			o.method = .lh0
			o.crc = w.copy_stored(src, at, len, name, index)!
			o.csize = len
		}
	}

	again :: w.build_header(&o)!
	if again != hlen {
		return error('lha: header for "${name}" changed size while writing it'@error, code: c_err_generic)
	}
	w.dst.write_at(offset, w.hdr, hlen)!
	w.count++
	return
}

pub fn (w &Writer) add_memory(name string, p &u8, n u64, eo EntryOptions) ! {
	src :: io.new_reader_from_memory(p, n, w.allocator)!
	w.add_reader(name, src, u64(0), n, eo) or {
		src.free()
		return err
	}
	src.free()
	return
}

pub fn (w &Writer) add_bytes(name string, data []u8, eo EntryOptions) ! {
	if data.len == 0 {
		w.add_memory(name, nil, u64(0), eo)!
		return
	}
	w.add_memory(name, &u8(data.data), u64(data.len), eo)!
	return
}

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
// `/` is appended to `name` if it does not already end in one, which is how LHA marks a directory.
pub fn (w &Writer) add_dir(name string, eo EntryOptions) ! {
	nlen :: int(name.len)
	if nlen == 0 {
		return error('lha: directory entry name can not be empty', code: c_err_unsupported)
	}
	mode := eo.unix_mode
	if mode == u16(0) {
		mode = c_unix_mode_dir
	}
	if (&u8(name.str))[nlen - 1] == c_slash {
		w.add_memory(name, nil, u64(0), EntryOptions{
			...eo
			method:    .lhd
			unix_mode: mode
			attribute: c_attr_directory
		})!
		return
	}
	buf := &u8(w.allocator.alloc(u64(nlen + 2)))
	if buf == nil {
		return error('lha: can not allocate directory name', code: c_err_io)
	}
	defer {
		w.allocator.free(buf)
	}
	mem.memcpy(buf, name.str, isize(nlen))
	buf[nlen] = c_slash
	buf[nlen + 1] = 0
	slashed :string: string{
		str: buf
		len: u32(nlen + 1)
	}
	w.add_memory(slashed, nil, u64(0), EntryOptions{
		...eo
		method:    .lhd
		unix_mode: mode
		attribute: c_attr_directory
	})!
	return
}

// finish writes the end-of-archive mark.
//
// After `finish()` is called, the archive is complete. So writer accepts no further entries.
// finish returns the total size of the archive in bytes.
pub fn (w &Writer) finish() !u64 {
	if w.closed {
		return error('lha: archive has already been finished', code: c_err_generic)
	}
	wr_u8(w.hdr, 0, u8(0))
	w.dst.write(w.hdr, 1)!
	w.dst.flush()!
	w.closed = true
	if w.opts.on_progress != nil {
		ok :: w.opts.on_progress(Progress{
			op:          .finalize
			entry_index: -1
			entry_count: w.count
			entry_name:  ''
			entry_done:  u64(w.count)
			entry_total: u64(w.count)
			total_done:  u64(w.count)
			total_total: u64(w.count)
		}, w.opts.user_data)
		if !ok {
			return error('lha: cancelled while finishing the archive', code: c_err_cancelled)
		}
	}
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
