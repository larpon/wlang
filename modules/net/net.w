// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// The `net` module provides IPv4 (BSD) sockets via libc, and via Winsock on Windows.
$import mem
$import time

$load './poll.w'

libc :: $system_library 'libc'
$c libc {
	#include <errno.h>
	$flag .ld -lc
}

libsock :: $system_library 'libc'
$c libsock {
	#include <sys/socket.h>
	#include <netinet/in.h>
	#include <netdb.h>
	#include <unistd.h>
	#include <fcntl.h>
	#include <poll.h>
	$flag .ld -lc
}

ws2_32 :: $system_library 'ws2_32'
$c ws2_32 {
	#include <winsock2.h>
	#include <ws2tcpip.h>
	$flag .ld -lws2_32
}

// TODO: needs a C header parser. These are POSIX values used by the module.
c_af_inet :: 2
c_sock_stream :: 1
c_sock_dgram :: 2
c_ipproto_udp :: 17
c_ipproto_tcp :: 6

// `SOL_SOCKET` and `SO_REUSEADDR` differ between Linux and the BSDs
c_sol_socket :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd || @os.windows { 0xffff } $else { 1 }
c_so_reuseaddr :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd || @os.windows { 4 } $else { 2 }

// `MSG_DONTWAIT` single recv/send call non-blocking without touching socket flags.
// `recv_dontwait`/`recvfrom_dontwait` in non-blocking socket on Windows.
c_msg_dontwait :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd { 0x80 } $else $if @os.windows { 0 } $else { 0x40 }

// `FIONBIO`, the Winsock `ioctlsocket` command toggling non-blocking mode
c_fionbio :: i32(-2147195266) // 0x8004667e

// `WSAECONNRESET` on a UDP socket reports an ICMP "port unreachable" for an earlier `sendto`
c_udp_connreset :: $if @os.windows { 10054 } $else { -1 }

// `EAGAIN`
c_eagain :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
	35
} $else $if @os.windows {
	10035
} $else $if @os.wasm32_emcc {
	6
} $else {
	11
}

// `EINPROGRESS` reported by a non-blocking `connect`, Winsock reports `WSAEWOULDBLOCK`
c_einprogress :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
	36
} $else $if @os.windows {
	10035
} $else $if @os.wasm32_emcc {
	26
} $else {
	115
}

// `ETIMEDOUT`
c_etimedout :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
	60
} $else $if @os.windows {
	10060
} $else $if @os.wasm32_emcc {
	73
} $else {
	110
}

c_so_error :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd || @os.windows { 0x1007 } $else { 4 } // `SO_ERROR`
c_eintr :: $if @os.windows { 10004 } $else $if @os.wasm32_emcc { 27 } $else { 4 } // `EINTR`, `WSAEINTR` on Windows
c_f_getfl :: 3 // `F_GETFL`
c_f_setfl :: 4 // `F_SETFL`
c_o_nonblock :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd { 4 } $else { 0x800 } // `O_NONBLOCK`

// sockaddr_in C `struct sockaddr_in`.
//
// On the BSDs the leading `u16` is really `u8 sin_len` followed by `u8 sin_family`,
// which `family_value` accounts for.
@[typedef]
struct sockaddr_in {
	sin_family u16
	sin_port   u16 // network byte order
	sin_addr   u32 // network byte order
	sin_zero   [8]u8
}

// c_max_addrinfo_nodes caps the `getaddrinfo` list walk.
c_max_addrinfo_nodes :: 64

// C mess:
// BSDs + Windows has `ai_canonname` before `ai_addr`, glibc the other way around.
//  Windows' `size_t ai_addrlen` reads as the `u32` below plus padding on little endian
$if @os.macos || @os.ios || @os.freebsd || @os.openbsd || @os.windows {
	@[typedef]
	struct addrinfo {
		ai_flags     int
		ai_family    int
		ai_socktype  int
		ai_protocol  int
		ai_addrlen   u32
		ai_canonname &void
		ai_addr      &void
		ai_next      &void
	}
} $else {
	@[typedef]
	struct addrinfo {
		ai_flags     int
		ai_family    int
		ai_socktype  int
		ai_protocol  int
		ai_addrlen   u32
		ai_addr      &void
		ai_canonname &void
		ai_next      &void
	}
}

// AddrInfoOut receives the `struct addrinfo **` result list of `getaddrinfo`.
struct AddrInfoOut {
	p &void
}

// family_value returns the value for the leading `u16` of a `sockaddr_in`.
//
// NOTE: On little endian BSDs the low byte is `sin_len` (16) and the high byte is `sin_family` (2)
fn family_value() u16 {
	$if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
		return u16(c_af_inet) << 8 | u16(16)
	}
	return u16(c_af_inet)
}

// PollFd C `struct pollfd`, Winsock `WSAPOLLFD` on Windows.
$if @os.windows {
	struct PollFd {
		fd      u64
		events  i16
		revents i16
	}
} $else {
	struct PollFd {
		fd      int
		events  i16
		revents i16
	}
}

$if @os.windows {
	fn c_socket(domain int, type int, protocol int) int $foreign ws2_32 'socket'

	fn c_bind(fd int, addr &sockaddr_in, addrlen u32) int $foreign ws2_32 'bind'

	fn c_connect(fd int, addr &sockaddr_in, addrlen u32) int $foreign ws2_32 'connect'

	fn c_listen(fd int, backlog int) int $foreign ws2_32 'listen'

	fn c_accept(fd int, addr &sockaddr_in, addrlen &u32) int $foreign ws2_32 'accept'

	fn c_sendto(fd int, buf &void, len usize, flags int, addr &sockaddr_in, addrlen u32) isize $foreign ws2_32 'sendto'

	fn c_recvfrom(fd int, buf &void, len usize, flags int, addr &sockaddr_in, addrlen &u32) isize $foreign ws2_32 'recvfrom'

	fn c_send(fd int, buf &void, len usize, flags int) isize $foreign ws2_32 'send'

	fn c_recv(fd int, buf &void, len usize, flags int) isize $foreign ws2_32 'recv'

	fn c_setsockopt(fd int, level int, optname int, optval &void, optlen u32) int $foreign ws2_32 'setsockopt'

	fn c_getsockname(fd int, addr &sockaddr_in, addrlen &u32) int $foreign ws2_32 'getsockname'

	fn c_getsockopt(fd int, level int, optname int, optval &void, optlen &u32) int $foreign ws2_32 'getsockopt'

	fn c_wsa_poll(fds &PollFd, nfds u32, timeout int) int $foreign ws2_32 'WSAPoll'

	fn c_close(fd int) int $foreign ws2_32 'closesocket'
	fn c_shutdown(fd int, how int) int $foreign ws2_32 'shutdown'

	fn c_getaddrinfo(node &char, service &char, hints &addrinfo, res &AddrInfoOut) int $foreign ws2_32 'getaddrinfo'

	fn c_freeaddrinfo(res &void) $foreign ws2_32 'freeaddrinfo'

	fn c_ioctlsocket(fd int, cmd i32, argp &u32) int $foreign ws2_32 'ioctlsocket'

	fn c_wsa_startup(version u16, data &void) int $foreign ws2_32 'WSAStartup'

	fn c_wsa_get_last_error() int $foreign ws2_32 'WSAGetLastError'

	fn c_wsa_set_last_error(code int) $foreign ws2_32 'WSASetLastError'
} $else {
	fn c_socket(domain int, type int, protocol int) int $foreign libsock 'socket'

	fn c_bind(fd int, addr &sockaddr_in, addrlen u32) int $foreign libsock 'bind'

	fn c_connect(fd int, addr &sockaddr_in, addrlen u32) int $foreign libsock 'connect'

	fn c_listen(fd int, backlog int) int $foreign libsock 'listen'

	fn c_accept(fd int, addr &sockaddr_in, addrlen &u32) int $foreign libsock 'accept'

	fn c_sendto(fd int, buf &void, len usize, flags int, addr &sockaddr_in, addrlen u32) isize $foreign libsock 'sendto'

	fn c_recvfrom(fd int, buf &void, len usize, flags int, addr &sockaddr_in, addrlen &u32) isize $foreign libsock 'recvfrom'

	fn c_send(fd int, buf &void, len usize, flags int) isize $foreign libsock 'send'

	fn c_recv(fd int, buf &void, len usize, flags int) isize $foreign libsock 'recv'

	fn c_setsockopt(fd int, level int, optname int, optval &void, optlen u32) int $foreign libsock 'setsockopt'

	fn c_getsockname(fd int, addr &sockaddr_in, addrlen &u32) int $foreign libsock 'getsockname'

	fn c_getsockopt(fd int, level int, optname int, optval &void, optlen &u32) int $foreign libsock 'getsockopt'

	fn c_poll(fds &PollFd, nfds u64, timeout int) int $foreign libsock 'poll'

	fn c_fcntl(fd int, cmd int, arg int) int $foreign libsock 'fcntl'

	fn c_close(fd int) int $foreign libsock 'close'
	fn c_shutdown(fd int, how int) int $foreign libsock 'shutdown'

	fn c_getaddrinfo(node &char, service &char, hints &addrinfo, res &AddrInfoOut) int $foreign libsock 'getaddrinfo'

	fn c_freeaddrinfo(res &void) $foreign libsock 'freeaddrinfo'

	fn c_gai_strerror(code int) &char $foreign libsock 'gai_strerror'
}

// `dest` is a typed struct pointer rather than `&void` on purpose for FFI interop...
fn c_memcpy_addrinfo(dest &addrinfo, src &void, n usize) &void $foreign libc 'memcpy'

fn c_memcpy_sockaddr(dest &sockaddr_in, src &void, n usize) &void $foreign libc 'memcpy'

fn c_strerror(code int) &char $foreign libc 'strerror'

fn c_errno_location() &int $foreign libc '__errno_location'

fn c_errno_bsd() &int $foreign libc '__error'

fn c_errno_android() &int $foreign libc '__errno'

// errno returns the calling thread's C `errno`.
pub fn errno() int {
	$if @os.linux || @os.wasm32_emcc {
		p :: c_errno_location()
		if p == nil {
			return 0
		}
		return *p
	} $else $if @os.android {
		return *c_errno_android()
	} $else $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
		p :: c_errno_bsd()
		if p == nil {
			return 0
		}
		return *p
	} $else $if @os.windows {
		return c_wsa_get_last_error()
	}
	return 0
}

// __net_started is `true` once Winsock is initialized.
__net_started := false

// ensure_started initializes Winsock on first use, a no-op on other systems.
fn ensure_started() {
	$if @os.windows {
		if !__net_started {
			wsa_data := [512]u8{} // `WSADATA` is 408 bytes on 64-bit Windows
			c_wsa_startup(u16(0x0202), &void(&wsa_data))
			__net_started = true
		}
	}
}

// recv_dontwait is `recv` with `MSG_DONTWAIT`, on Windows by switching `fd` to non-blocking.
fn recv_dontwait(fd int, buf &void, len usize) isize {
	$if @os.windows {
		on := u32(1)
		c_ioctlsocket(fd, c_fionbio, &on)
		n :: c_recv(fd, buf, len, 0)
		e :: c_wsa_get_last_error()
		off := u32(0)
		c_ioctlsocket(fd, c_fionbio, &off)
		c_wsa_set_last_error(e)
		return n
	} $else {
		return c_recv(fd, buf, len, c_msg_dontwait)
	}
}

// recvfrom_dontwait is `recvfrom` with `MSG_DONTWAIT`, on Windows by switching `fd` to non-blocking.
fn recvfrom_dontwait(fd int, buf &void, len usize, addr &sockaddr_in, addrlen &u32) isize {
	$if @os.windows {
		on := u32(1)
		c_ioctlsocket(fd, c_fionbio, &on)
		n :: c_recvfrom(fd, buf, len, 0, addr, addrlen)
		e :: c_wsa_get_last_error()
		off := u32(0)
		c_ioctlsocket(fd, c_fionbio, &off)
		c_wsa_set_last_error(e)
		return n
	} $else {
		return c_recvfrom(fd, buf, len, c_msg_dontwait, addr, addrlen)
	}
}

// is_would_block returns `true` if `code` is the errno of a non-blocking call that would have blocked.
pub fn is_would_block(code int) bool {
	return code == c_eagain
}

// set_blocking switches `fd` between blocking and non-blocking mode.
fn set_blocking(fd int, is_blocking bool) {
	$if @os.windows {
		mode := u32(if is_blocking { 0 } else { 1 })
		c_ioctlsocket(fd, c_fionbio, &mode)
	} $else {
		flags :: c_fcntl(fd, c_f_getfl, 0)
		c_fcntl(fd, c_f_setfl, if is_blocking { flags & ~c_o_nonblock } else { flags | c_o_nonblock })
	}
}

// poll_writable waits up to `timeout_ms` for `fd` to become writable and returns the poll result.
fn poll_writable(fd int, timeout_ms int) int {
	$if @os.windows {
		pfd := PollFd{fd: u64(fd), events: c_pollout}
		return c_wsa_poll(&pfd, 1, timeout_ms)
	} $else {
		pfd := PollFd{fd: fd, events: c_pollout}
		deadline_ns :: time.sys_mono_now() + u64(timeout_ms) * 1000000
		wait_ms := timeout_ms
		for {
			ready :: c_poll(&pfd, 1, wait_ms)
			if ready >= 0 || errno() != c_eintr {
				return ready
			}
			// signal interrupt. Wait only until deadline
			if timeout_ms >= 0 {
				now_ns :: time.sys_mono_now()
				wait_ms = if now_ns >= deadline_ns { 0 } else { int((deadline_ns - now_ns + 999999) / 1000000) }
			}
		}
		return -1
	}
}

// local_addr_of returns the address socket of `fd`.
fn local_addr_of(fd int) !Addr {
	sa := sockaddr_in{}
	len := u32(16)
	if c_getsockname(fd, &sa, &len) != 0 {
		return error('net: getsockname() failed (errno ${errno()})'@error, code: errno())
	}
	return addr_from_sockaddr(&sa)
}

// error_msg returns a copy of the libc `strerror(code)` text.
pub fn error_msg(code int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	p :: c_strerror(code)
	if p == nil {
		return ''
	}
	return cstring_to_wstring(&u8(p), alloc)
}

// htons returns `v` converted from host to network byte order.
@[inline]
pub fn htons(v u16) u16 {
	x :: u32(v)
	return u16(((x & 0xff) << 8) | ((x >> 8) & 0xff))
}

// ntohs returns `v` converted from network to host byte order.
@[inline]
pub fn ntohs(v u16) u16 {
	return htons(v)
}

// htonl returns `v` converted from host to network byte order.
@[inline]
pub fn htonl(v u32) u32 {
	return ((v & 0x0000_00ff) << 24) | ((v & 0x0000_ff00) << 8) | ((v & 0x00ff_0000) >> 8) | ((v & 0xff00_0000) >> 24)
}

// ntohl returns `v` converted from network to host byte order.
@[inline]
pub fn ntohl(v u32) u32 {
	return htonl(v)
}

// Addr is an IPv4 endpoint. `ip` and `port` are kept in host byte order
pub struct Addr {
	ip   u32
	port u16
}

// addr_any returns the wildcard address `0.0.0.0` on `port`.
@[inline]
pub fn addr_any(port u16) Addr {
	return Addr{ip: 0, port: port}
}

// addr_loopback returns `127.0.0.1` on `port`.
@[inline]
pub fn addr_loopback(port u16) Addr {
	return Addr{ip: 0x7f00_0001, port: port}
}

// make_addr returns an `Addr` built from four address octets and a port.
@[inline]
pub fn make_addr(a u8, b u8, c u8, d u8, port u16) Addr {
	ip :: (u32(a) << 24) | (u32(b) << 16) | (u32(c) << 8) | u32(d)
	return Addr{ip: ip, port: port}
}

// is_zero returns `true` when the address holds neither an IP nor a port.
@[inline]
pub fn (a &Addr) is_zero() bool {
	return a.ip == 0 && a.port == 0
}

// ip_str returns the dotted quad form of the address, without the port.
pub fn (a &Addr) ip_str(al mem.Allocator) string {
	alloc :: __pick_allocator(al, context.@allocator)
	o0 :: (a.ip >> 24) & 0xff
	o1 :: (a.ip >> 16) & 0xff
	o2 :: (a.ip >> 8) & 0xff
	o3 :: a.ip & 0xff
	return '${o0}.${o1}.${o2}.${o3}'@(alloc)
}

// str returns the `host:port` form of the address.
pub fn (a &Addr) str(al mem.Allocator) string {
	alloc :: __pick_allocator(al, context.@allocator)
	o0 :: (a.ip >> 24) & 0xff
	o1 :: (a.ip >> 16) & 0xff
	o2 :: (a.ip >> 8) & 0xff
	o3 :: a.ip & 0xff
	return '${o0}.${o1}.${o2}.${o3}:${a.port}'@(alloc)
}

fn (a &Addr) to_sockaddr() sockaddr_in {
	return sockaddr_in{
		sin_family: family_value()
		sin_port:   htons(a.port)
		sin_addr:   htonl(a.ip)
	}
}

fn addr_from_sockaddr(sa &sockaddr_in) Addr {
	return Addr{
		ip:   ntohl(sa.sin_addr)
		port: ntohs(sa.sin_port)
	}
}

// parse_ipv4 returns the `Addr` for a dotted quad `text` on `port`, or `none` when malformed.
pub fn parse_ipv4(text string, port u16) ?Addr {
	octets := [4]u32{}
	seen := 0
	value := u32(0)
	digits := 0
	zero :: u32(`0`)
	nine :: u32(`9`)
	dot :: u32(`.`)
	for i := 0; i < int(text.len); i++ {
		ch :: u32(text.at(i))
		if ch >= zero && ch <= nine {
			value = value * 10 + (ch - zero)
			if value > 255 {
				return none
			}
			digits++
			continue
		}
		if ch == dot {
			if digits == 0 || seen >= 3 {
				return none
			}
			octets[seen] = value
			seen++
			value = 0
			digits = 0
			continue
		}
		return none
	}
	if digits == 0 || seen != 3 {
		return none
	}
	octets[3] = value
	ip :: (octets[0] << 24) | (octets[1] << 16) | (octets[2] << 8) | octets[3]
	return Addr{ip: ip, port: port}
}

// is_hostname_safe returns `true` when `host` holds only characters legal in a DNS name.
//
// NOTE: anything outside `[A-Za-z0-9.-]` is refused
pub fn is_hostname_safe(host string) bool {
	if host == '' || int(host.len) > 253 {
		return false
	}
	for i := 0; i < int(host.len); i++ {
		ch :: u32(host.at(i))
		is_digit :: ch >= u32(`0`) && ch <= u32(`9`)
		is_lower :: ch >= u32(`a`) && ch <= u32(`z`)
		is_upper :: ch >= u32(`A`) && ch <= u32(`Z`)
		is_punct :: ch == u32(`.`) || ch == u32(`-`)
		if !is_digit && !is_lower && !is_upper && !is_punct {
			return false
		}
	}
	return true
}

// gai_error_msg returns a copy of the libc `gai_strerror(code)` text.
//
// The `getaddrinfo` codes are their own set, `strerror` does not describe them.
fn gai_error_msg(code int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		// `gai_strerror` is a header macro on Windows
		return 'getaddrinfo error ${code}'@(alloc)
	} $else {
		p :: c_gai_strerror(code)
		if p == nil {
			return ''
		}
		return cstring_to_wstring(&u8(p), alloc)
	}
}

// resolve returns the first IPv4 address `host` resolves to, on `port`.
pub fn resolve(host string, port u16) !Addr {
	if host == '' {
		return error('net: cannot resolve an empty host')
	}
	if direct := parse_ipv4(host, port) {
		return direct
	}
	if !is_hostname_safe(host) {
		return error('net: refusing to resolve "${host}": not a valid hostname'@error)
	}
	// Ask for *one* IPv4 UDP entry per address and not one per socket type
	hints := addrinfo{
		ai_family:   c_af_inet
		ai_socktype: c_sock_dgram
	}
	out := AddrInfoOut{}
	ensure_started()
	code :: c_getaddrinfo(host.str, nil, &hints, &out)
	if code != 0 {
		return error('net: cannot resolve "${host}" (${gai_error_msg(code, context.error_allocator)})'@error, code: code)
	}

	ip := u32(0)
	found := false
	node := out.p

	for i := 0; i < c_max_addrinfo_nodes; i++ {
		if node == nil {
			break
		}
		ai := addrinfo{}
		c_memcpy_addrinfo(&ai, node, usize($sizeof(addrinfo)))
		if ai.ai_family == c_af_inet && ai.ai_addr != nil && int(ai.ai_addrlen) >= $sizeof(sockaddr_in) {
			sa := sockaddr_in{}
			c_memcpy_sockaddr(&sa, ai.ai_addr, usize($sizeof(sockaddr_in)))
			ip = ntohl(sa.sin_addr)
			found = true
			break
		}
		node = ai.ai_next
	}
	c_freeaddrinfo(out.p)
	if !found {
		return error('net: "${host}" has no IPv4 address'@error)
	}
	return Addr{ip: ip, port: port}
}

// parse_endpoint returns the `Addr` for `text`, which may be `host`, `host:port` or `1.2.3.4:port`.
//
// NOTE: `default_port` is used when `text` has no port part
pub fn parse_endpoint(text string, default_port u16, a mem.Allocator) !Addr {
	alloc :: __pick_allocator(a, context.@allocator)
	if text == '' {
		return error('net: cannot parse an empty endpoint')
	}
	colon :: text.index_u8(`:`)
	if colon < 0 {
		return resolve(text, default_port)!
	}
	host :: text.substr(0, colon, alloc)
	port_text :: text.substr(colon + 1, int(text.len), alloc)
	defer {
		alloc.free(host.str)
		alloc.free(port_text.str)
	}
	if port_text == '' {
		return resolve(host, default_port)!
	}
	port_value :: port_text.int()
	if port_value <= 0 || port_value > 65535 {
		return error('net: bad port "${port_text}" in "${text}"'@error)
	}
	return resolve(host, u16(port_value))!
}

// UdpSocket is a UDP/IPv4 socket.
pub struct UdpSocket {
	fd int = -1
}

// udp_open returns a new (unbound) UDP socket.
pub fn udp_open() !UdpSocket {
	ensure_started()
	fd :: c_socket(c_af_inet, c_sock_dgram, c_ipproto_udp)
	if fd < 0 {
		return error('net: socket() failed (errno ${errno()})'@error, code: errno())
	}
	return UdpSocket{fd: fd}
}

// udp_bind returns a new UDP socket bound to `a`.
pub fn udp_bind(a Addr) !UdpSocket {
	s :: udp_open()!
	one := 1
	c_setsockopt(s.fd, c_sol_socket, c_so_reuseaddr, &one, 4)
	sa := a.to_sockaddr()
	if c_bind(s.fd, &sa, 16) != 0 {
		e :: errno()
		c_close(s.fd)
		return error('net: bind() to port ${a.port} failed (errno ${e})'@error, code: e)
	}
	return s
}

// udp_listen returns a new UDP socket bound to every interface on `port`.
pub fn udp_listen(port u16) !UdpSocket {
	return udp_bind(addr_any(port))!
}

// is_open returns `true` while the socket is open.
@[inline]
pub fn (s &UdpSocket) is_open() bool {
	return s.fd >= 0
}

// local_addr returns the address the socket is bound to.
pub fn (s &UdpSocket) local_addr() !Addr {
	return local_addr_of(s.fd)!
}

// send_to writes the first `len` bytes of `buf` to `to` and returns the number of bytes sent.
pub fn (s &UdpSocket) send_to(buf []u8, len int, to Addr) !int {
	if len <= 0 {
		return 0
	}
	sa := to.to_sockaddr()
	n :: c_sendto(s.fd, buf.data, usize(len), 0, &sa, 16)
	if n < 0 {
		e :: errno()
		if e == c_eagain {
			return 0
		}
		return error('net: sendto() failed (errno ${e})'@error, code: e)
	}
	return int(n)
}

// recv_from reads a datagram into `buf` without blocking and returns the byte count.
// recv_from returns 0 if no datagram is waiting. `from` receives the sender's address and can be `nil`.
pub fn (s &UdpSocket) recv_from(buf []u8, from &Addr) !int {
	sa := sockaddr_in{}
	len := u32(16)
	n :: recvfrom_dontwait(s.fd, buf.data, usize(buf.len), &sa, &len)
	if n < 0 {
		e :: errno()
		if e == c_eagain || e == c_udp_connreset {
			return 0
		}
		return error('net: recvfrom() failed (errno ${e})'@error, code: e)
	}
	if from != nil {
		from.ip = ntohl(sa.sin_addr)
		from.port = ntohs(sa.sin_port)
	}
	return int(n)
}

// close releases the socket descriptor.
pub fn (s &UdpSocket) close() {
	if s.fd >= 0 {
		c_close(s.fd)
		s.fd = -1
	}
}

// str returns a readable form of the socket.
pub fn (s UdpSocket) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	return 'net.UdpSocket{fd: ${s.fd}}'@(alloc)
}

// TcpSocket is a connected TCP/IPv4 stream.
pub struct TcpSocket {
	fd            int = -1
	is_connecting bool
}

// tcp_connect returns a TCP socket connected to `a`.
pub fn tcp_connect(a Addr) !TcpSocket {
	ensure_started()
	fd :: c_socket(c_af_inet, c_sock_stream, c_ipproto_tcp)
	if fd < 0 {
		return error('net: socket() failed (errno ${errno()})'@error, code: errno())
	}
	sa := a.to_sockaddr()
	if c_connect(fd, &sa, 16) != 0 {
		e :: errno()
		c_close(fd)
		return error('net: connect() failed (errno ${e})'@error, code: e)
	}
	return TcpSocket{fd: fd}
}

// tcp_connect_timeout returns a TCP socket connected to `a`, or error if a connection can not be done within `timeout_ms`.
pub fn tcp_connect_timeout(a Addr, timeout_ms int) !TcpSocket {
	s := tcp_connect_start(a)!
	if !s.is_connecting {
		set_blocking(s.fd, true)
		return s
	}
	ready :: poll_writable(s.fd, timeout_ms)
	if ready == 0 {
		s.close()
		return error('net: connect() to port ${a.port} timed out after ${timeout_ms} ms'@error, code: c_etimedout)
	}
	if ready < 0 {
		poll_error :: errno()
		s.close()
		return error('net: poll() failed (errno ${poll_error})'@error, code: poll_error)
	}
	s.finish_connect()!
	set_blocking(s.fd, true)
	return s
}

// tcp_connect_start returns a non-blocking TCP socket connecting to `a`.
// Call `finish_connect` once the socket is writable to finsih/finalize the connection.
pub fn tcp_connect_start(a Addr) !TcpSocket {
	ensure_started()
	fd :: c_socket(c_af_inet, c_sock_stream, c_ipproto_tcp)
	if fd < 0 {
		return error('net: socket() failed (errno ${errno()})'@error, code: errno())
	}
	set_blocking(fd, false)
	sa := a.to_sockaddr()
	if c_connect(fd, &sa, 16) != 0 {
		e :: errno()
		if e != c_einprogress && !is_would_block(e) {
			c_close(fd)
			return error('net: connect() failed (errno ${e})'@error, code: e)
		}
		return TcpSocket{fd: fd, is_connecting: true}
	}
	return TcpSocket{fd: fd}
}

// finish_connect finishes connecting socket `s` of `tcp_connect_start` when it is ready for write ops.
// finish_connect closes `s` and returns an error if the connection failed.
pub fn (s &TcpSocket) finish_connect() ! {
	if !s.is_connecting {
		return
	}
	so_error := 0
	so_error_len := u32(4)
	if c_getsockopt(s.fd, c_sol_socket, c_so_error, &so_error, &so_error_len) != 0 {
		so_error = errno()
	}
	if so_error != 0 {
		s.close()
		return error('net: connect() failed (errno ${so_error})'@error, code: so_error)
	}
	s.is_connecting = false
}

// write sends the first `len` bytes of `buf` and returns the number of bytes written.
pub fn (s &TcpSocket) write(buf []u8, len int) !int {
	if len <= 0 {
		return 0
	}
	n :: c_send(s.fd, buf.data, usize(len), 0)
	if n < 0 {
		e :: errno()
		if e == c_eagain {
			return 0
		}
		return error('net: send() failed (errno ${e})'@error, code: e)
	}
	return int(n)
}

// read fills `buf` without blocking and returns the byte count, or 0 when nothing is waiting.
pub fn (s &TcpSocket) read(buf []u8) !int {
	n :: recv_dontwait(s.fd, buf.data, usize(buf.len))
	if n < 0 {
		e :: errno()
		if e == c_eagain {
			return 0
		}
		return error('net: recv() failed (errno ${e})'@error, code: e)
	}
	return int(n)
}

// close releases the socket descriptor.
pub fn (s &TcpSocket) close() {
	if s.fd >= 0 {
		c_close(s.fd)
		s.fd = -1
	}
}

// str returns a readable form of the socket.
pub fn (s TcpSocket) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	return 'net.TcpSocket{fd: ${s.fd}}'@(alloc)
}

// TcpListener accepts inbound TCP/IPv4 connections.
pub struct TcpListener {
	fd int = -1
}

// tcp_listen returns a TCP listener bound to `a`.
pub fn tcp_listen(a Addr, backlog int) !TcpListener {
	ensure_started()
	fd :: c_socket(c_af_inet, c_sock_stream, c_ipproto_tcp)
	if fd < 0 {
		return error('net: socket() failed (errno ${errno()})'@error, code: errno())
	}
	one := 1
	c_setsockopt(fd, c_sol_socket, c_so_reuseaddr, &one, 4)
	sa := a.to_sockaddr()
	if c_bind(fd, &sa, 16) != 0 {
		e :: errno()
		c_close(fd)
		return error('net: bind() to port ${a.port} failed (errno ${e})'@error, code: e)
	}
	if c_listen(fd, backlog) != 0 {
		e :: errno()
		c_close(fd)
		return error('net: listen() failed (errno ${e})'@error, code: e)
	}
	return TcpListener{fd: fd}
}

// accept returns the next incoming connection. `from` will contain the peer address.
pub fn (l &TcpListener) accept(from &Addr) !TcpSocket {
	sa := sockaddr_in{}
	len := u32(16)
	conn_fd :: c_accept(l.fd, &sa, &len)
	if conn_fd < 0 {
		return error('net: accept() failed (errno ${errno()})'@error, code: errno())
	}
	if from != nil {
		from.ip = ntohl(sa.sin_addr)
		from.port = ntohs(sa.sin_port)
	}
	return TcpSocket{fd: conn_fd}
}

// local_addr returns the address of `l`.
pub fn (l &TcpListener) local_addr() !Addr {
	return local_addr_of(l.fd)!
}

// close releases the listener descriptor.
pub fn (l &TcpListener) close() {
	if l.fd >= 0 {
		c_close(l.fd)
		l.fd = -1
	}
}

// str returns a readable form of the listener.
pub fn (l TcpListener) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	return 'net.TcpListener{fd: ${l.fd}}'@(alloc)
}
