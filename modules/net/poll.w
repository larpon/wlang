// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import time

// Event flags of `poll` or `WSAPoll` on Windows.
pub c_pollin :: $if @os.windows { i16(0x0300) } $else { i16(0x0001) } // `POLLIN`, `POLLRDNORM | POLLRDBAND` on Windows
pub c_pollout :: $if @os.windows { i16(0x0010) } $else { i16(0x0004) } // `POLLOUT`, `POLLWRNORM` on Windows
pub c_pollerr :: $if @os.windows { i16(0x0001) } $else { i16(0x0008) } // `POLLERR`
pub c_pollhup :: $if @os.windows { i16(0x0002) } $else { i16(0x0010) } // `POLLHUP`
pub c_pollnval :: $if @os.windows { i16(0x0004) } $else { i16(0x0020) } // `POLLNVAL`

c_msg_nosignal :: $if @os.linux || @os.android || @os.wasm32_emcc {
	0x4000
} $else $if @os.freebsd {
	0x20000
} $else $if @os.openbsd {
	0x400
} $else {
	0
} // `MSG_NOSIGNAL`
c_sol_socket_macos :: 0xffff // `SOL_SOCKET` on macOS
c_so_nosigpipe :: 0x1022 // `SO_NOSIGPIPE` on macOS
c_shut_wr :: 1 // `SHUT_WR`, `SD_SEND` on Windows

// set_nonblocking sets socket `fd` as non-blocking.
pub fn set_nonblocking(fd int) ! {
	$if @os.windows {
		on := u32(1)
		if c_ioctlsocket(fd, c_fionbio, &on) != 0 {
			e :: errno()
			return error('net: ioctlsocket() failed (errno ${e})'@error, code: e)
		}
	} $else {
		flags :: c_fcntl(fd, c_f_getfl, 0)
		if flags < 0 || c_fcntl(fd, c_f_setfl, flags | c_o_nonblock) != 0 {
			e :: errno()
			return error('net: fcntl() failed (errno ${e})'@error, code: e)
		}
	}
}

// set_no_sigpipe sets socket `fd` to not raise `SIGPIPE` on writes. Should only be needed on macOS.
pub fn set_no_sigpipe(fd int) ! {
	$if @os.macos || @os.ios {
		on := 1
		if c_setsockopt(fd, c_sol_socket_macos, c_so_nosigpipe, &on, u32(4)) != 0 {
			e :: errno()
			return error('net: setsockopt(SO_NOSIGPIPE) failed (errno ${e})'@error, code: e)
		}
	}
}

pub enum IOResult {
	ok
	not_ready
	eof
	failed
}

// read_nonblocking reads a maximum of `len` bytes from socket `fd` into `buf`.
// read_nonblocking returns the number of bytes read. `0` is retuned for all other `result`s except `.ok`.
pub fn read_nonblocking(fd int, buf &u8, len int, result &IOResult) int {
	if len <= 0 {
		*result = .ok
		return 0
	}
	got :: c_recv(fd, buf, usize(len), 0)
	if got > isize(0) {
		*result = .ok
		return int(got)
	}
	if got == isize(0) {
		*result = .eof
		return 0
	}
	*result = io_result_of_errno(errno())
	return 0
}

// write_nonblocking writes a maximum of `len` bytes from `buf` to socket `fd`.
// write_nonblocking returns the number of bytes written. `0` is retuned for all other `result`s except `.ok`.
pub fn write_nonblocking(fd int, buf &u8, len int, result &IOResult) int {
	if len <= 0 {
		*result = .ok
		return 0
	}
	sent :: c_send(fd, buf, usize(len), c_msg_nosignal)
	if sent >= isize(0) {
		*result = .ok
		return int(sent)
	}
	*result = io_result_of_errno(errno())
	return 0
}

// io_result_of_errno returns `.not_ready` for "retry later" errnos and `.failed` for any other.
fn io_result_of_errno(code int) IOResult {
	if is_would_block(code) || code == c_eintr {
		return .not_ready
	}
	return .failed
}

// close_write shuts down the sending half of socket `fd`.
pub fn close_write(fd int) {
	if fd >= 0 {
		c_shutdown(fd, c_shut_wr)
	}
}

// close_fd closes socket `fd`.
pub fn close_fd(fd int) {
	if fd >= 0 {
		c_close(fd)
	}
}

// Poller watches a set of socket descriptors, each paired with a token of the caller.
//
// ```w
// p := net.make_poller(64)
// p.add(listener.fd, net.c_pollin, u64(0))
// p.wait(500)!
// for i in 0..p.len() {
//   if p.is_readable(i) {
//     handle(p.token(i))
//   }
// }
// p.free()
// ```
pub struct Poller {
	fds    []PollFd
	tokens []u64
}

// make_poller returns a `Poller` with capacity for `cap` descriptors, allocated via `a`.
pub fn make_poller(cap int, a mem.Allocator) Poller {
	alloc :: __pick_allocator(a, context.@allocator)
	return Poller{
		fds:    []PollFd{cap: cap, @allocator: alloc}
		tokens: []u64{cap: cap, @allocator: alloc}
	}
}

// new_poller returns a heap allocated `Poller` with capacity for `cap` descriptors.
pub fn new_poller(cap int, a mem.Allocator) &Poller {
	alloc :: __pick_allocator(a, context.@allocator)
	p := &Poller{@allocator: alloc}
	*p = make_poller(cap, alloc)
	return p
}

// free_poller frees `p` made by `new_poller`, and its memory.
pub fn free_poller(p &Poller, a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	p.free()
	alloc.free(&void(p))
}

// len returns the number of descriptors watched by `p`.
pub fn (p &Poller) len() int {
	return p.fds.len
}

// add adds `fd` to watch for `events`, paired with `token`.
pub fn (p &Poller) add(fd int, events i16, token u64) {
	$if @os.windows {
		p.fds << PollFd{fd: u64(fd), events: events}
	} $else {
		p.fds << PollFd{fd: fd, events: events}
	}
	p.tokens << token
}

// remove_at removes the descriptor in slot `i`.
// NOTE: the last slot moves to `i`. Slot indices thus change on all `remove_at` calls.
pub fn (p &Poller) remove_at(i int) {
	last :: p.fds.len - 1
	if i < 0 || i > last {
		return
	}
	if i != last {
		p.fds[i] = p.fds[last]
		p.tokens[i] = p.tokens[last]
	}
	p.fds.pop()
	p.tokens.pop()
}

// fd returns the descriptor at slot `i`.
pub fn (p &Poller) fd(i int) int {
	return int(p.fds[i].fd)
}

// token returns the token of slot `i`.
pub fn (p &Poller) token(i int) u64 {
	return p.tokens[i]
}

// set_events replaces the watched events of slot `i`.
pub fn (p &Poller) set_events(i int, events i16) {
	p.fds[i].events = events
}

// events returns the watched events of slot `i`.
pub fn (p &Poller) events(i int) i16 {
	return p.fds[i].events
}

// ready_events returns the events `wait` reported for slot `i`.
pub fn (p &Poller) ready_events(i int) i16 {
	return p.fds[i].revents
}

// is_readable returns `true` if slot `i` has data waiting, or reached end of stream.
pub fn (p &Poller) is_readable(i int) bool {
	return (p.fds[i].revents & (c_pollin | c_pollhup | c_pollerr | c_pollnval)) != i16(0)
}

// is_writable returns `true` if slot `i` can be written to without blocking.
pub fn (p &Poller) is_writable(i int) bool {
	return (p.fds[i].revents & c_pollout) != i16(0)
}

// has_failed returns `true` if slot `i` reported an error, a hangup or a closed descriptor.
pub fn (p &Poller) has_failed(i int) bool {
	return (p.fds[i].revents & (c_pollerr | c_pollhup | c_pollnval)) != i16(0)
}

// wait waits until a watched descriptor is ready or `timeout_ms` passes, forever for a negative `timeout_ms`.
// wait returns the number of ready descriptors, `0` if interrupted.
pub fn (p &Poller) wait(timeout_ms int) !int {
	ready := 0
	$if @os.windows {
		if p.fds.len == 0 {
			// `WSAPoll` refuses an empty set
			time.sleep(i64(int_max(timeout_ms, 0)) * time.millisecond)
			return 0
		}
		ready = c_wsa_poll(&PollFd(p.fds.data), u32(p.fds.len), timeout_ms)
	} $else {
		ready = c_poll(&PollFd(p.fds.data), u64(p.fds.len), timeout_ms)
	}
	if ready < 0 {
		e :: errno()
		if e == c_eintr {
			return 0
		}
		return error('net: poll() failed (errno ${e})'@error, code: e)
	}
	return ready
}

// clear removes all watched descriptors, keeping the allocated capacity.
pub fn (p &Poller) clear() {
	p.fds.len = 0
	p.tokens.len = 0
}

// free frees memory of `p`.
pub fn (p &Poller) free() {
	p.fds.free()
	p.tokens.free()
}
