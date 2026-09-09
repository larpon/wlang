libc :: $system_library 'libc'

$c libc {
	#include <stdlib.h>
}

@[foreign: libc]
pub struct div_t {
	quot int
	rem  int
}

fn main() {
	d := div_t{quot: 1, rem: 2}
	println(d.quot)
}
