// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module iostream

// TODO: Add TCP and unix sockets support here someday :)
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>

fn C.read(fd i32, buf voidptr, n usize) isize
fn C.write(fd i32, buf voidptr, n usize) isize
fn C.close(fd i32) i32
fn C.open(path &char, flags i32, mode u32) i32

@[heap]
pub struct IOStream {
pub mut:
	fd     i32
	eof    bool
	own_fd bool // if `true`, `close()` will release the fd
}

// new_from_fd returns a `IOStream` from an existing `fd`, the `fd` is marked as "not owned" by the returned `IOStream`.
pub fn new_from_fd(fd i32) &IOStream {
	return &IOStream{
		fd:     fd
		own_fd: false
	}
}

// new_from_stdin returns a `IOStream` reading from fd 0.
pub fn new_from_stdin() &IOStream {
	return new_from_fd(0)
}

// new_from_stdout returns a `IOStream` writing to fd 1.
pub fn new_from_stdout() &IOStream {
	return new_from_fd(1)
}

// close releases the fd, but only if `IOStream` owns it (`own_fd == true`).
pub fn (mut s IOStream) close() {
	if s.own_fd && s.fd >= 0 {
		C.close(s.fd)
		s.fd = -1
	}
}

// read_exact reads `n` bytes from the stream.
pub fn (mut s IOStream) read_exact(n int) ![]u8 {
	if n < 0 {
		return error('(${@FILE_LINE}) read_exact: negative count ${n}')
	}
	mut buf := []u8{len: n}
	if n == 0 {
		return buf
	}
	mut got := 0
	for got < n {
		got_now := unsafe { C.read(s.fd, &buf[got], usize(n - got)) }
		if got_now < 0 {
			return error('(${@FILE_LINE}) read_exact: C.read failed (errno=${C.errno})')
		}
		if got_now == 0 {
			s.eof = true
			return error('(${@FILE_LINE}) read_exact: EOF (wanted ${n}, got ${got})')
		}
		got += int(got_now)
	}
	return buf
}

// write_all writes the entire `buf` or returns an error.
pub fn (mut s IOStream) write_all(buf []u8) ! {
	if buf.len == 0 {
		return
	}
	mut sent := 0
	for sent < buf.len {
		n := unsafe { C.write(s.fd, &buf[sent], usize(buf.len - sent)) }
		if n <= 0 {
			return error('(${@FILE_LINE}) write_all: C.write returned ${n} (errno=${C.errno})')
		}
		sent += int(n)
	}
}

// open_file_read opens `path` for reading.
pub fn open_file_read(path string) !&IOStream {
	fd := C.open(path.str, C.O_RDONLY, u32(0))
	if fd < 0 {
		return error('(${@FILE_LINE}) open_file_read: open("${path}") failed (errno=${C.errno})')
	}
	return &IOStream{
		fd:     fd
		own_fd: true
	}
}

// open_file_write opens (creates/truncates) `path` for writing (mode 0644).
pub fn open_file_write(path string) !&IOStream {
	fd := C.open(path.str, C.O_WRONLY | C.O_CREAT | C.O_TRUNC, u32(0o644))
	if fd < 0 {
		return error('(${@FILE_LINE}) open_file_write: open("${path}") failed (errno=${C.errno})')
	}
	return &IOStream{
		fd:     fd
		own_fd: true
	}
}
