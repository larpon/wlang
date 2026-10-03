libc :: $system_library 'libc'
$c libc {
	#include <sys/uio.h>
	$flag .ld -lc
}

@[typedef]
struct iovec {
	iov_base &void
	iov_len  usize
}

fn c_writev(fd int, iov &iovec, iovcnt int) isize $foreign libc 'writev'

fn test_ffi_libc_struct_with_pointer_field() {
	line :: 'the pointer field reached libc\n'
	iov := iovec{
		iov_base: line.str
		iov_len:  usize(line.len)
	}
	assert int(c_writev(1, &iov, 1)) == int(line.len)
	assert iov.iov_base != nil
	assert int(iov.iov_len) == int(line.len)
	assert int(c_writev(1, &iov, 1)) == int(line.len)
}
