libc_mre :: $system_library 'libc'

$c libc_mre {
	#include <stdlib.h>
}

@[foreign: libc_mre]
struct div_t {
	quot int
}

fn main() {
	println($sizeof(div_t).str())
}
