// TODO: only a single element is exercised. TCC has some weird segfaults when handling these, it seems `gcc` has not.
$test {
	os: linux
	w_flags: --cc=gcc
}

libc :: $system_library 'libc'
$c libc {
	#include <time.h>
}

fn tzset() $foreign libc

tzname :[2]&char: $foreign libc

fn test_ffi_libc_var_fixed_array_tzname_linux() {
	tzset()

	assert tzname.len == 2

	zone := tzname[0]
	assert u64(zone) != u64(0)

	other := tzname[1]
	assert u64(other) != u64(0)
}
