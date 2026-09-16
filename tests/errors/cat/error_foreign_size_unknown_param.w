libc_mre :: $system_library 'libc'

$c libc_mre {
	#include <stdlib.h>
}

@[foreign: libc_mre]
struct div_t {
	quot int
}

fn take(d div_t) int {
	return d.quot
}

fn main() {
	println(take(div_t{}).str())
}
