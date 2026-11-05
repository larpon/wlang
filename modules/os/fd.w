// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// low level operations with file descriptors/handles

// `select` of libc, a library of its own, so `<sys/select.h>` is only included on the targets that call it
libselect :: $system_library 'libc'
$c libselect {
	#include <sys/select.h>
}

ws2_32 :: $system_library 'ws2_32'
$c ws2_32 {
	#include <winsock2.h>
	$flag .ld -lws2_32
}

$if @os.windows {
	fn crt_close(fd int) int $foreign crt '_close'

	fn crt_write(fd int, buf &void, count u32) int $foreign crt '_write'

	fn c_ws_select(nfds int, readfds &void, writefds &void, exceptfds &void, timeout &void) int $foreign ws2_32 'select'
} $else {
	fn c_select(nfds int, readfds &void, writefds &void, exceptfds &void, timeout &void) int $foreign libselect 'select'
}

// fd_close closes the file descriptor. It returns 0 on success.
pub fn fd_close(fd int) int {
	if fd == -1 {
		return 0
	}
	$if @os.windows {
		return crt_close(fd)
	} $else {
		return c_close(fd)
	}
}

// fd_write writes the given string to the file descriptor.
// It blocks until all the data in the string is written.
pub fn fd_write(fd int, s string) {
	if fd == -1 {
		return
	}
	sp := s.str
	remaining := int(s.len)
	for remaining > 0 {
		written := 0
		$if @os.windows {
			written = crt_write(fd, sp, u32(remaining))
		} $else {
			written = int(c_write(fd, sp, usize(remaining)))
		}
		if written < 0 {
			return
		}
		remaining = remaining - written
		sp = sp + written
	}
}

// fd_slurp reads all the remaining data from the file descriptor (allocated via `a`).
pub fn fd_slurp(fd int, a mem.Allocator) []string {
	alloc :: __pick_allocator(a, context.@allocator)
	res := []string{@allocator: alloc}
	if fd == -1 {
		return res
	}
	for {
		s :: fd_read_string(fd, 4096, alloc)
		if s.len == 0 {
			alloc.free(s.str)
			break
		}
		res << s
	}
	return res
}

// fd_read_string reads up to `maxbytes` from the file descriptor (allocated via `a`).
// It returns an empty string at the end of the data, or if the read fails (V's `fd_read`).
pub fn fd_read_string(fd int, maxbytes int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf := &u8(alloc.alloc(u64(maxbytes + 1)))
	nbytes := 0
	if fd != -1 {
		nbytes = fd_read(fd, buf, maxbytes) or { 0 }
	}
	buf[nbytes] = 0
	return string{
		str: buf
		len: u32(nbytes)
	}
}

// c_fd_set_size is size in bytes of C's `fd_set`, a bit per file descriptor below `FD_SETSIZE` (1024).
// `FD_ZERO`, `FD_SET` and `FD_ISSET` are C macros, so the bits are set and tested on the bytes directly
// (the `long`/`int` words of glibc and the BSDs give the same bytes on little endian targets).
c_fd_set_size :: 128

// c_win_fd_setsize is Winsock's `FD_SETSIZE`, its `fd_set` is a count followed by an array of `SOCKET`s.
c_win_fd_setsize :: 64

// WinFdSet mirrors Winsock's `fd_set`.
struct WinFdSet {
	fd_count u32
	fd_array [c_win_fd_setsize]u64
}

// Timeval mirrors C's `struct timeval`.
struct Timeval {
	tv_sec  u64
	tv_usec u64
}

// fd_is_pending returns true, when there is pending data, waiting to be read from file descriptor `fd`.
// If the file descriptor is closed, or if reading from it, will block (there is no data), fd_is_pending returns false.
pub fn fd_is_pending(fd int) bool {
	ts := Timeval{
		tv_sec:  0
		tv_usec: 0
	}
	$if @os.windows {
		read_set := WinFdSet{}
		read_set.fd_array[0] = u64(fd)
		read_set.fd_count = 1
		res := c_ws_select(fd + 1, &read_set, nil, nil, &ts)
		if res > 0 {
			for i := 0; i < int(read_set.fd_count); i++ {
				if read_set.fd_array[i] == u64(fd) {
					return true
				}
			}
		}
	} $else {
		read_set := [c_fd_set_size]u8{}
		read_set[fd / 8] = read_set[fd / 8] | u8(1 << (fd % 8))
		res :: c_select(fd + 1, &read_set, nil, nil, &ts)
		if res > 0 {
			if (read_set[fd / 8] & u8(1 << (fd % 8))) != 0 {
				return true
			}
		}
	}
	return false
}
