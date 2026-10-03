libdecl :: $system_library 'libc'

$c libdecl {
	#include "@code.root/foreign_struct_declared_size.h"
}

// the real C type is `{ int a; int b; long long c; }`: 16 bytes, 8 byte aligned
@[foreign: libdecl; size: 16; align: 8; typedef]
struct W_DeclaredSize {
	a int
}

fn test_foreign_struct_declared_size() {
	assert $sizeof(W_DeclaredSize) == 16
	assert $typeof(W_DeclaredSize).size == 16

	arr := []W_DeclaredSize{len: 3}
	assert arr.elem_size == 16
	assert arr.len == 3
	arr.free()

	m := #[int]W_DeclaredSize{}
	assert m.value_bytes == 16
	m.free()

	v := W_DeclaredSize{
		a: 7
	}
	v.a = v.a + 1
	println('${v.a} ${$sizeof(W_DeclaredSize)}')
}
