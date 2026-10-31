libdecl :: $system_library 'libc'

$c libdecl {
	#include "@code.root/foreign_struct_declared_size.h"
}

@[foreign: libdecl; size: 16; align: 8; typedef]
struct W_DeclaredSize {
	a int
}

fn c_memset(p &void, c int, n isize) &void $foreign libdecl 'memset'

fn test_foreign_struct_declared_size_local_is_not_overwritten() {
	v := W_DeclaredSize{}
	after := []int{}
	after << 7
	c_memset(&v, 0xff, 16)
	assert after.len == 1
	assert after[0] == 7
	after.free()
}
