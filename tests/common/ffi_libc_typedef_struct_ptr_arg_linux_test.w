$test {
	os: linux
	w_flags: -cc gcc -cflags -Werror=incompatible-pointer-types
}

libc :: $system_library 'libc'
$c libc {
	#include <time.h>
	$flag .ld -lc
}

@[typedef]
struct c_ts {
	tv_sec  i64
	tv_nsec i64
}

fn c_clock_gettime(clk int, ts &c_ts) int $foreign libc 'clock_gettime'

fn test_typedef_struct_ptr_arg_compiles_with_a_strict_cc() {
	ts := c_ts{}
	assert c_clock_gettime(1, &ts) == 0
	assert ts.tv_sec > 0
}
