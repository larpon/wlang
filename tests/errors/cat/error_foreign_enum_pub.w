// w:fmt off
libc :: $system_library 'libc'

$c libc {
	#include <stdlib.h>
}
@[foreign: libc]
pub enum ClockId {
	realtime  = 0
	monotonic = 1
}

fn main() {
	println(int(ClockId.monotonic))
}
