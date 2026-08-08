// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `io` module provide random access byte streams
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
}

pub struct Reader {
	type        Type
	fp          &void // C `FILE *` when `type == .file`
	base        &u8 // block when `type == .memory`
	total       u64 // total bytes available for reading
	pos         u64 // (cached) stream position, only meaningful when `type == .file`
	pos_known   bool // `false` on *failed* reads
	owns_handle bool // close the file / free the block in `close()`
	allocator   mem.Allocator
}

// new_reader_from_file returns a `Reader` for the file at `path`.
pub fn new_reader_from_file(path string, a mem.Allocator) !&Reader {
	alloc :: __pick_allocator(a, context.@allocator)
	fp :: os.vfopen(path, 'rb', alloc)!
	total := stream_size(fp) or {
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

// stream_size returns the size in bytes of the open file `fp`.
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

// size returns number of readable bytes.
pub fn (r &Reader) size() u64 {
	return r.total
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
	if off > r.total || u64(n) > r.total - off {
		return error('io: read of ${n} bytes at offset ${off} runs past the end of the stream (${r.total} bytes)'@error)
	}
	if r.type == .memory {
		mem.memcpy(dst, r.base + int(off), isize(n))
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

// grow grows `w` by `need` bytes.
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
	w.close() or {	}
	if w.type == .memory && w.owns_handle && w.base != nil {
		w.allocator.free(w.base)
		w.base = nil
	}
	w.cap = u64(0)
	w.len = u64(0)
	w.allocator.free(w)
}
