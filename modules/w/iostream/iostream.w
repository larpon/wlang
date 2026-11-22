// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Port of the host's `iostream/iostream.v`.
$import mem

// TODO: Add TCP and unix sockets support here someday :)
libc :: $system_library 'libc'
$c libc {
	#include <unistd.h>
	#include <fcntl.h>
	#include <errno.h>
	$flag .ld -lc
}

fn c_read(fd i32, buf &void, n usize) isize $foreign libc 'read'

fn c_write(fd i32, buf &void, n usize) isize $foreign libc 'write'

fn c_close(fd i32) i32 $foreign libc 'close'

fn c_open(path &char, flags i32, mode u32) i32 $foreign libc 'open'

$if @os.linux || @os.wasm32_emcc {
	errno :int: $foreign libc fn '__errno_location'
} $else $if @os.android {
	errno :int: $foreign libc fn '__errno'
} $else $if @os.macos || @os.ios {
	errno :int: $foreign libc fn '__error'
} $else $if @os.windows {
	errno :int: $foreign libc fn '_errno'
}

// TODO: needs a C header parser:
$if @os.macos || @os.ios {
	c_o_rdonly :: i32(0x0000)
	c_o_wronly :: i32(0x0001)
	c_o_creat :: i32(0x0200)
	c_o_trunc :: i32(0x0400)
} $else $if @os.windows {
	// `_O_BINARY` is part of every mode, the file bytes must not be translated
	c_o_rdonly :: i32(0x8000)
	c_o_wronly :: i32(0x8001)
	c_o_creat :: i32(0x0100)
	c_o_trunc :: i32(0x0200)
} $else {
	c_o_rdonly :: i32(0)
	c_o_wronly :: i32(1)
	c_o_creat :: i32(64)
	c_o_trunc :: i32(512)
}

pub struct IOStream {
	fd        i32
	eof       bool
	own_fd    bool // if `true`, `close()` will release the fd
	allocator mem.Allocator
}

// new_from_fd returns a `IOStream` from an existing `fd`, the `fd` is marked as "not owned" by the returned `IOStream`.
pub fn new_from_fd(fd i32, a mem.Allocator) &IOStream {
	alloc :: __pick_allocator(a, context.@allocator)
	return &IOStream{
		fd:         fd
		own_fd:     false
		allocator:  alloc
		@allocator: alloc
	}
}

// new_from_stdin returns a `IOStream` reading from fd 0.
pub fn new_from_stdin(a mem.Allocator) &IOStream {
	return new_from_fd(0, a)
}

// new_from_stdout returns a `IOStream` writing to fd 1.
pub fn new_from_stdout(a mem.Allocator) &IOStream {
	return new_from_fd(1, a)
}

// close releases the fd, but only if `IOStream` owns it (`own_fd == true`).
pub fn (s &IOStream) close() {
	if s.own_fd && s.fd >= 0 {
		c_close(s.fd)
		s.fd = -1
	}
}

// free frees the stream itself.
pub fn (s &IOStream) free() {
	al := s.allocator
	al.free(s)
}

// read_exact reads `n` bytes from the stream.
pub fn (s &IOStream) read_exact(n int) ![]u8 {
	if n < 0 {
		return error('(${@code.file}:${@code.line}) read_exact: negative count ${n}'@error)
	}
	buf :: []u8{len: n, @allocator: s.allocator}
	if n == 0 {
		return buf
	}
	got := 0
	for got < n {
		got_now := c_read(s.fd, &u8(buf.data) + got, usize(n - got))
		if got_now < 0 {
			return error('(${@code.file}:${@code.line}) read_exact: C.read failed (errno=${errno})'@error)
		}
		if got_now == 0 {
			s.eof = true
			return error('(${@code.file}:${@code.line}) read_exact: EOF (wanted ${n}, got ${got})'@error)
		}
		got += int(got_now)
	}
	return buf
}

// write_all writes the entire `buf` or returns an error.
pub fn (s &IOStream) write_all(buf []u8) ! {
	if buf.len == 0 {
		return
	}
	sent := 0
	for sent < buf.len {
		n := c_write(s.fd, &u8(buf.data) + sent, usize(buf.len - sent))
		if n <= 0 {
			return error('(${@code.file}:${@code.line}) write_all: C.write returned ${n} (errno=${errno})'@error)
		}
		sent += int(n)
	}
}

// open_file_read opens `path` for reading.
pub fn open_file_read(path string, a mem.Allocator) !&IOStream {
	alloc :: __pick_allocator(a, context.@allocator)
	fd :: c_open(&char(path.str), c_o_rdonly, u32(0))
	if fd < 0 {
		return error('(${@code.file}:${@code.line}) open_file_read: open("${path}") failed (errno=${errno})'@error)
	}
	return &IOStream{
		fd:         fd
		own_fd:     true
		allocator:  alloc
		@allocator: alloc
	}
}

// open_file_write opens (creates/truncates) `path` for writing (mode 0644).
pub fn open_file_write(path string, a mem.Allocator) !&IOStream {
	alloc :: __pick_allocator(a, context.@allocator)
	fd :: c_open(&char(path.str), c_o_wronly | c_o_creat | c_o_trunc, u32(0o644))
	if fd < 0 {
		return error('(${@code.file}:${@code.line}) open_file_write: open("${path}") failed (errno=${errno})'@error)
	}
	return &IOStream{
		fd:         fd
		own_fd:     true
		allocator:  alloc
		@allocator: alloc
	}
}
