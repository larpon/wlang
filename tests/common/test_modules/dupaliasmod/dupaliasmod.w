libc :: $system_library 'libc'

$c libc {
	#include <stdlib.h>
}

@[foreign: libc; typedef]
struct div_t {
	quot int
	rem  int
}

pub alias Div = div_t

pub alias Division = div_t
