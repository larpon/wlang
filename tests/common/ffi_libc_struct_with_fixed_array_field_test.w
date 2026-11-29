libc :: $system_library 'libc'
$c libc {
	#include <sys/socket.h>
	#include <netinet/in.h>
	#include <unistd.h>
	$flag .ld -lc
}

$if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
	// the BSDs start with the length
	@[typedef]
	struct c_sockaddr_in {
		sin_len    u8
		sin_family u8
		sin_port   u16
		sin_addr   [4]u8
		sin_zero   [8]u8
	}
} $else {
	@[typedef]
	struct c_sockaddr_in {
		sin_family u16
		sin_port   u16
		sin_addr   [4]u8
		sin_zero   [8]u8
	}
}

fn c_socket(domain int, type int, protocol int) int $foreign libc 'socket'

fn c_bind(fd int, addr &c_sockaddr_in, addrlen u32) int $foreign libc 'bind'

fn c_getsockname(fd int, addr &c_sockaddr_in, addrlen &u32) int $foreign libc 'getsockname'

fn c_close(fd int) int $foreign libc 'close'

fn test_ffi_libc_struct_with_fixed_array_field() {
	assert $sizeof(c_sockaddr_in) == 16

	fd :: c_socket(2, 2, 17) // AF_INET, SOCK_DGRAM, IPPROTO_UDP
	assert fd >= 0

	sa := c_sockaddr_in{
		sin_family: 2
		sin_addr:   [4]u8{127, 0, 0, 1}
	}
	assert c_bind(fd, &sa, 16) == 0

	out := c_sockaddr_in{}
	len := u32(16)
	assert c_getsockname(fd, &out, &len) == 0
	assert out.sin_family == 2
	assert out.sin_port != 0
	println('bound to ${out.sin_addr[0]}.${out.sin_addr[1]}.${out.sin_addr[2]}.${out.sin_addr[3]}')
	assert out.sin_addr[0] == 127
	assert out.sin_addr[1] == 0
	assert out.sin_addr[2] == 0
	assert out.sin_addr[3] == 1

	for i := 0; i < 8; i++ {
		assert out.sin_zero[i] == 0
	}
	c_close(fd)
}
