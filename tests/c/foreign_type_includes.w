$import mem

libprobe :: $system_library 'libc'

$c libprobe {
	#include "@code.root/foreign_type_includes.h"
}

@[foreign: libprobe; typedef]
struct W_ProbeType {}

fn main() {
	raw :: mem.malloc(usize(4))
	p :: &W_ProbeType(raw)
	assert p != nil
	mem.free(raw)
}
