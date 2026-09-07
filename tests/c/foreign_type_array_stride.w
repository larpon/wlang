// A `@[foreign]` struct is declared with only the fields W needs, so W can not size it -
// the C backend leaves the byte size of array elements and map key/values to `sizeof()`.
libstride :: $system_library 'libc'

$c libstride {
	#include "@code.root/foreign_type_array_stride.h"
}

// The real C type is `{ int a; int b; long long c; }` = 16 bytes, W declares 4 bytes of it.
@[foreign: libstride]
struct W_StrideType {
	a int
}

// an alias must resolve to the same thing - the size and the `@[foreign]` check have to agree
alias Stride = W_StrideType

c_size :: 16

fn main() {
	// `[]T{len:}` -> `__new_array_init`
	filled := []W_StrideType{len: 3}
	assert filled.elem_size == c_size
	assert filled.len == 3
	filled.free()

	// `[]T{}` / `[a, b]` -> `__new_array`
	empty := []W_StrideType{}
	assert empty.elem_size == c_size
	empty.free()

	// `#[K]V{}` -> `__new_map`
	m := #[int]W_StrideType{}
	assert m.value_bytes == c_size
	m.free()

	// through an `alias`
	aliased := []Stride{len: 2}
	assert aliased.elem_size == c_size
	aliased.free()
	am := #[int]Stride{}
	assert am.value_bytes == c_size
	am.free()
}
