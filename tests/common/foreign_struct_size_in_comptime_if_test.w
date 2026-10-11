libdecl :: $system_library 'libc'

$c libdecl {
	#include "@code.root/foreign_struct_declared_size.h"
}

c_pick_first :: false

$if c_pick_first {
	@[foreign: libdecl; size: 32; align: 8; typedef]
	struct W_DeclaredSize {
		a int
	}
} $else {
	@[foreign: libdecl; size: 16; align: 8; typedef]
	struct W_DeclaredSize {
		a int
	}
}

fn test_foreign_struct_size_in_comptime_if() {
	assert $sizeof(W_DeclaredSize) == 16
	assert $typeof(W_DeclaredSize).size == 16
	arr := []W_DeclaredSize{len: 2}
	assert arr.elem_size == 16
	arr.free()
}
