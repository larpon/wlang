libstride :: $system_library 'libc'

$c libstride {
	#include "@code.root/foreign_type_array_stride.h"
}

@[foreign: libstride; typedef]
struct W_StrideType {
	a int
}

alias Stride = W_StrideType

c_size :: 16

fn main() {
	filled := []W_StrideType{len: 3}
	assert filled.elem_size == c_size
	assert filled.len == 3
	filled.free()

	empty := []W_StrideType{}
	assert empty.elem_size == c_size
	empty.free()

	m := #[int]W_StrideType{}
	assert m.value_bytes == c_size
	m.free()

	aliased := []Stride{len: 2}
	assert aliased.elem_size == c_size
	aliased.free()
	am := #[int]Stride{}
	assert am.value_bytes == c_size
	am.free()
}
