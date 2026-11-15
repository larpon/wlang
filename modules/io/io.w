// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `io` module provide random access byte streams
//
// A `Reader` reads from a file, memory or callbacks with `read_at` or in order with `read`.
// A `Writer` writes to a file, memory or callbacks.
//
// ```w
// $import io
//
// fn main() {
//   r := io.new_reader_from_file('data.bin') or { panic(err.msg()) }
//   defer { r.free() }
//   buf := []u8{len: 16}
//   r.read_at(u64(0), buf.data, buf.len) or { panic(err.msg()) }
// }
// ```
$import mem
$import os

pub enum Type {
	file
	memory
	custom
}

// ReadFn reads up to `n` bytes at the position of `user_data` into `dst`. ReadFn returns bytes read, `0` at end or `-1` on error.
pub alias ReadFn = fn (user_data &void, dst &u8, n int) int

// WriteFn writes `n` bytes of `src` at the position of `user_data` and returns bytes written, or `-1` on error.
pub alias WriteFn = fn (user_data &void, src &u8, n int) int

// SeekFn sets the position of `user_data` to `offset` and returns `true` on success.
pub alias SeekFn = fn (user_data &void, offset u64) bool

pub struct Reader {
	type        Type
	fp          &void // C `FILE *` when `type == .file`
	base        &u8 // block when `type == .memory`
	user_data   &void // user object when `type == .custom`
	read_fn     ReadFn = nil
	seek_fn     SeekFn = nil
	total       u64 // total bytes available for reading
	has_total   bool = true // `false` if `total` is unknown
	pos         u64 // (cached) stream position, only meaningful when `type == .file` or `.custom`
	pos_known   bool // `false` on *failed* reads
	cursor      u64 // position of `read`
	owns_handle bool // close the file / free the block in `close()`
	allocator   mem.Allocator
}

@[params]
pub struct ReaderCallbacks {
	user_data &void
	read_fn   ReadFn = nil
	seek_fn   SeekFn = nil // `nil` if `user_data` can only be read in order
	size      i64 = -1 // `-1` if unknown
	allocator mem.Allocator
}

// new_reader_from_file returns a `Reader` for the file at `path`.
pub fn new_reader_from_file(path string, a mem.Allocator) !&Reader {
	alloc :: __pick_allocator(a, context.@allocator)
	fp :: os.vfopen(path, 'rb', alloc)!
	total :: stream_size(fp) or {
		os.fclose(fp)
		return err
	}
	return &Reader{
		type:        .file
		fp:          fp
		base:        nil
		total:       total
		pos:         u64(0)
		pos_known:   true
		owns_handle: true
		allocator:   alloc
		@allocator:  alloc
	}
}

// new_reader_from_memory returns a `Reader` for `size` bytes in `p`.
// NOTE: `p` memory belongs to the caller / outlives `Reader`...
pub fn new_reader_from_memory(p &u8, size u64, a mem.Allocator) !&Reader {
	alloc :: __pick_allocator(a, context.@allocator)
	if p == nil && size != u64(0) {
		return error('io: new_reader_from_memory called with a nil pointer and a size of ${size}'@error)
	}
	return &Reader{
		type:        .memory
		fp:          nil
		base:        p
		total:       size
		pos:         u64(0)
		pos_known:   true
		owns_handle: false
		allocator:   alloc
		@allocator:  alloc
	}
}

// new_reader_from_bytes returns a `Reader` for `b`.
// NOTE: `b` memory belongs to the caller / outlives `Reader`...
pub fn new_reader_from_bytes(b []u8, a mem.Allocator) !&Reader {
	if b.len == 0 {
		return new_reader_from_memory(nil, u64(0), a)!
	}
	return new_reader_from_memory(&u8(b.data), u64(b.len), a)!
}

// new_reader_from_callbacks returns a `Reader` that reads `cfg.user_data` with `cfg.read_fn` and `cfg.seek_fn`.
// NOTE: `cfg.user_data` belongs to the caller / outlives `Reader`...
pub fn new_reader_from_callbacks(cfg ReaderCallbacks) !&Reader {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	if cfg.read_fn == nil {
		return error('io: new_reader_from_callbacks called without a `read_fn`')
	}
	return &Reader{
		type:        .custom
		fp:          nil
		base:        nil
		user_data:   cfg.user_data
		read_fn:     cfg.read_fn
		seek_fn:     cfg.seek_fn
		total:       if cfg.size < 0 { u64(0) } else { u64(cfg.size) }
		has_total:   cfg.size >= 0
		pos_known:   true
		owns_handle: false
		allocator:   alloc
		@allocator:  alloc
	}
}

fn stream_size(fp &void) !u64 {
	if os.fseek(fp, i64(0), os.c_seek_end) != 0 {
		return error('io: can not seek to end of stream')
	}
	raw :: os.ftell(fp)
	if raw < i64(0) {
		return error('io: can not determine size of stream')
	}
	if os.fseek(fp, i64(0), os.c_seek_set) != 0 {
		return error('io: can not rewind stream')
	}
	return u64(raw)
}

// size returns number of readable bytes, or `0` if unknown.
pub fn (r &Reader) size() u64 {
	return r.total
}

// has_size returns `true` if `size` is known.
pub fn (r &Reader) has_size() bool {
	return r.has_total
}

// read reads up to `n` bytes at the `read` position into `dst` and advances the position. read returns the bytes read, or `0` at end.
pub fn (r &Reader) read(dst &u8, n int) !int {
	if n < 0 {
		return error('io: read called with a negative length (${n})'@error)
	}
	count := n
	if r.has_total {
		left :: if r.cursor >= r.total { u64(0) } else { r.total - r.cursor }
		if u64(count) > left {
			count = int(left)
		}
	}
	if count == 0 {
		return 0
	}
	if r.type != .custom {
		r.read_at(r.cursor, dst, count)!
		r.cursor += u64(count)
		return count
	}
	r.seek_custom(r.cursor)!
	got := 0
	for got < count {
		k :: r.read_fn(r.user_data, dst + isize(got), count - got)
		if k < 0 {
			r.pos_known = false
			return error('io: read at offset ${r.cursor + u64(got)} failed'@error)
		}
		if k == 0 {
			break
		}
		got += k
	}
	r.pos = r.cursor + u64(got)
	r.cursor = r.pos
	return got
}

// read_full reads *exactly* `n` bytes at the `read` position into `dst` and advances the position.
pub fn (r &Reader) read_full(dst &u8, n int) ! {
	got :: r.read(dst, n)!
	if got != n {
		return error('io: unexpected end of stream, wanted ${n} bytes but got ${got}'@error)
	}
}

// seek sets the `read` position to `off`.
pub fn (r &Reader) seek(off u64) ! {
	if r.has_total && off > r.total {
		return error('io: cannot seek to offset ${off} past the end of the stream (${r.total} bytes)'@error)
	}
	if r.type == .custom && r.seek_fn == nil && off != r.cursor {
		return error('io: the stream can not seek'@error)
	}
	r.cursor = off
}

// tell returns the `read` position.
pub fn (r &Reader) tell() u64 {
	return r.cursor
}

fn (r &Reader) seek_custom(off u64) ! {
	if r.pos_known && r.pos == off {
		return
	}
	if r.seek_fn == nil || !r.seek_fn(r.user_data, off) {
		r.pos_known = false
		return error('io: cannot seek to offset ${off}'@error)
	}
	r.pos = off
	r.pos_known = true
}

// read_at reads *exactly* `n` bytes at `off` into `dst`.
// NOTE: Reading *past* the end is an error.
pub fn (r &Reader) read_at(off u64, dst &u8, n int) ! {
	if n < 0 {
		return error('io: read_at called with a negative length (${n})'@error)
	}
	if n == 0 {
		return
	}
	if r.has_total && (off > r.total || u64(n) > r.total - off) {
		return error('io: read of ${n} bytes at offset ${off} runs past the end of the stream (${r.total} bytes)'@error)
	}
	if r.type == .memory {
		mem.memcpy(dst, r.base + int(off), isize(n))
		return
	}
	if r.type == .custom {
		here :: r.cursor
		r.cursor = off
		r.read_full(dst, n) or {
			r.cursor = here
			return err
		}
		r.cursor = here
		return
	}
	if off > os.c_off_max {
		return error('io: offset ${off} is too large to seek to'@error)
	}
	if !r.pos_known || r.pos != off {
		if os.fseek(r.fp, i64(off), os.c_seek_set) != 0 {
			return error('io: cannot seek to offset ${off}'@error)
		}
		r.pos = off
		r.pos_known = true
	}
	got :: int(os.fread(dst, usize(1), usize(n), r.fp))
	if got != n {
		r.pos_known = false
		return error('io: short read at offset ${off}, wanted ${n} bytes but got ${got}'@error)
	}
	r.pos = off + u64(n)
}

// close closes the reader.
pub fn (r &Reader) close() {
	if r.type == .file {
		if r.fp != nil && r.owns_handle {
			os.fclose(r.fp)
		}
		r.fp = nil
	} else if r.owns_handle && r.base != nil {
		r.allocator.free(r.base)
		r.base = nil
	}
	r.total = u64(0)
}

// free closes `r` and free *itself*.
pub fn (r &Reader) free() {
	r.close()
	r.allocator.free(r)
}

// Writer is a seekable byte "sink".
pub struct Writer {
	type        Type
	fp          &void // C `FILE *` if `type == .file`
	base        &u8 // block if `type == .memory`
	user_data   &void // user object if `type == .custom`
	write_fn    WriteFn = nil
	seek_fn     SeekFn = nil
	cap         u64 // allocated bytes of `base`
	len         u64 // offset written so far "stream size"
	pos         u64 // current writer position
	owns_handle bool // free `base` memory in `close()` if `true`
	allocator   mem.Allocator
}

// new_writer_to_file returns a `Writer` to new file at `path`.
// NOTE: new_writer_to_file will truncate any existing file at `path`
pub fn new_writer_to_file(path string, a mem.Allocator) !&Writer {
	alloc :: __pick_allocator(a, context.@allocator)
	fp :: os.vfopen(path, 'wb', alloc)!
	return &Writer{
		type:        .file
		fp:          fp
		base:        nil
		cap:         u64(0)
		len:         u64(0)
		pos:         u64(0)
		owns_handle: true
		allocator:   alloc
		@allocator:  alloc
	}
}

@[params]
pub struct WriterCallbacks {
	user_data &void
	write_fn  WriteFn = nil
	seek_fn   SeekFn = nil // `nil` if `user_data` can only be written in order
	allocator mem.Allocator
}

// new_writer_to_callbacks returns a `Writer` that writes to `cfg.user_data` with `cfg.write_fn` and `cfg.seek_fn`.
// NOTE: `cfg.user_data` belongs to the caller / outlives `Writer`...
pub fn new_writer_to_callbacks(cfg WriterCallbacks) !&Writer {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	if cfg.write_fn == nil {
		return error('io: new_writer_to_callbacks called without a `write_fn`')
	}
	return &Writer{
		type:        .custom
		fp:          nil
		base:        nil
		user_data:   cfg.user_data
		write_fn:    cfg.write_fn
		seek_fn:     cfg.seek_fn
		owns_handle: false
		allocator:   alloc
		@allocator:  alloc
	}
}

// new_writer_to_memory returns a `Writer` ready to write `cap` bytes to memory allocated by `a`.
// pass `0` as `cap` to grow on demand. Use `bytes()` to get at the result and `free()` to release after copying out the written bytes.
pub fn new_writer_to_memory(cap u64, a mem.Allocator) !&Writer {
	alloc :: __pick_allocator(a, context.@allocator)
	base := &u8(nil)
	if cap > u64(0) {
		base = &u8(alloc.alloc(cap))
		if base == nil {
			return error('io: cannot reserve ${cap} bytes for an in memory stream'@error)
		}
	}
	return &Writer{
		type:        .memory
		fp:          nil
		base:        base
		cap:         cap
		len:         u64(0)
		pos:         u64(0)
		owns_handle: true
		allocator:   alloc
		@allocator:  alloc
	}
}

fn (w &Writer) grow(need u64) ! {
	if need <= w.cap {
		return
	}
	ncap := if w.cap > u64(0) { w.cap } else { u64(4096) }
	for ncap < need {
		ncap = ncap * u64(2)
	}
	nbase := &u8(w.allocator.alloc(ncap))
	if nbase == nil {
		return error('io: cannot grow the in memory stream to ${ncap} bytes'@error)
	}
	if w.base != nil {
		if w.len > u64(0) {
			mem.memcpy(nbase, w.base, isize(w.len))
		}
		w.allocator.free(w.base)
	}
	w.base = nbase
	w.cap = ncap
}

// write write `n` bytes of `p` from current position.
pub fn (w &Writer) write(p &u8, n int) ! {
	if n < 0 {
		return error('io: write called with a negative length (${n})'@error)
	}
	if n == 0 {
		return
	}
	if w.type == .memory {
		w.grow(w.pos + u64(n))!
		mem.memcpy(w.base + int(w.pos), p, isize(n))
	} else if w.type == .custom {
		put :: w.write_fn(w.user_data, p, n)
		if put != n {
			return error('io: short write, wanted ${n} bytes but wrote ${put}'@error)
		}
	} else {
		put :: int(os.fwrite(p, usize(1), usize(n), w.fp))
		if put != n {
			return error('io: short write, wanted ${n} bytes but wrote ${put}'@error)
		}
	}
	w.pos = w.pos + u64(n)
	if w.pos > w.len {
		w.len = w.pos
	}
}

// write_at writes `n` bytes of `p` at `off` then restore previous position.
// NOTE: `off + n` should not run past what has already been written (patches bytes), it does *not* extend the stream.
pub fn (w &Writer) write_at(off u64, p &u8, n int) ! {
	if n <= 0 {
		return
	}
	if off + u64(n) > w.len {
		return error('io: write_at would extend the stream past its current end'@error)
	}
	if w.type == .memory {
		mem.memcpy(w.base + int(off), p, isize(n))
		return
	}
	here :: w.pos
	if w.type == .custom {
		if w.seek_fn == nil || !w.seek_fn(w.user_data, off) {
			return error('io: cannot seek to offset ${off} to patch the stream'@error)
		}
		put :: w.write_fn(w.user_data, p, n)
		if put != n {
			return error('io: short write while patching, wanted ${n} bytes but wrote ${put}'@error)
		}
		if !w.seek_fn(w.user_data, here) {
			return error('io: cannot seek back to offset ${here} after patching'@error)
		}
		return
	}
	if off > os.c_off_max || here > os.c_off_max {
		return error('io: offset ${off} is too large to seek to'@error)
	}
	if os.fseek(w.fp, i64(off), os.c_seek_set) != 0 {
		return error('io: cannot seek to offset ${off} to patch the stream'@error)
	}
	put :: int(os.fwrite(p, usize(1), usize(n), w.fp))
	if put != n {
		return error('io: short write while patching, wanted ${n} bytes but wrote ${put}'@error)
	}
	if os.fseek(w.fp, i64(here), os.c_seek_set) != 0 {
		return error('io: cannot seek back to offset ${here} after patching'@error)
	}
	w.pos = here
}

// truncate truncates everything written past `off` and leave the write position at `off`.
// This can be used to e.g. "undo" a write.
pub fn (w &Writer) truncate(off u64) ! {
	if off > w.len {
		return error('io: cannot truncate to offset ${off}, only ${w.len} bytes have been written'@error)
	}
	if w.type == .custom {
		if off != w.pos && (w.seek_fn == nil || !w.seek_fn(w.user_data, off)) {
			return error('io: cannot seek back to offset ${off}'@error)
		}
	}
	if w.type == .file {
		if off > os.c_off_max {
			return error('io: offset ${off} is too large to seek to'@error)
		}
		if os.fseek(w.fp, i64(off), os.c_seek_set) != 0 {
			return error('io: cannot seek back to offset ${off}'@error)
		}
	}
	w.pos = off
	w.len = off
}

// seek sets the write position to `off`. Next writes overwrite bytes from `off`.
// NOTE: `off` must not be past what has already been written
pub fn (w &Writer) seek(off u64) ! {
	if off > w.len {
		return error('io: cannot seek to offset ${off}, only ${w.len} bytes have been written'@error)
	}
	if w.type == .custom && off != w.pos && (w.seek_fn == nil || !w.seek_fn(w.user_data, off)) {
		return error('io: cannot seek to offset ${off}'@error)
	}
	if w.type == .file {
		if off > os.c_off_max {
			return error('io: offset ${off} is too large to seek to'@error)
		}
		if os.fseek(w.fp, i64(off), os.c_seek_set) != 0 {
			return error('io: cannot seek to offset ${off}'@error)
		}
	}
	w.pos = off
}

// tell returns current write position.
pub fn (w &Writer) tell() u64 {
	return w.pos
}

// size returns total number of bytes written.
pub fn (w &Writer) size() u64 {
	return w.len
}

// bytes returns `w`'s internal memory writer bytes (empty for file writers).
pub fn (w &Writer) bytes() []u8 {
	out := []u8{}
	if w.type != .memory || w.base == nil || w.len == u64(0) {
		return out
	}
	out.data = w.base
	out.len = int(w.len)
	out.cap = int(w.cap)
	return out
}

// data returns the raw pointer to `w`'s internal memory block, or `nil` if `w` is a file writer.
pub fn (w &Writer) data() &u8 {
	if w.type != .memory {
		return nil
	}
	return w.base
}

// flush flush a file writer's bytes to the OS/file.
pub fn (w &Writer) flush() ! {
	if w.type == .file && w.fp != nil {
		if os.fflush(w.fp) != 0 {
			return error('io: flushing the stream failed')
		}
	}
}

// close flushes and closes a file writer.
// NOTE: A memory writer will still have its bytes. Use `free()` release
pub fn (w &Writer) close() ! {
	if w.type != .file || w.fp == nil {
		return
	}
	failed :: os.ferror(w.fp) != 0
	closed := 0
	if w.owns_handle {
		closed = os.fclose(w.fp)
	}
	w.fp = nil
	if failed {
		return error('io: the stream reported a write error')
	}
	if closed != 0 {
		return error('io: closing the stream failed')
	}
}

// free closes `w`, releases any internal memory and then free itself also.
pub fn (w &Writer) free() {
	w.close() or {}
	if w.type == .memory && w.owns_handle && w.base != nil {
		w.allocator.free(w.base)
		w.base = nil
	}
	w.cap = u64(0)
	w.len = u64(0)
	w.allocator.free(w)
}
