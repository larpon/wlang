libmath :: $system_library 'libc'

$c libmath {
	#include "@code.root/foreign_struct_c_fn_fields.h"
}

@[c_abi]
alias AddFn = fn (a i32, b i32) i32

@[c_abi]
alias HalfFn = fn (x f64) f64

@[c_abi]
alias StoreFn = fn (dst &i32, value i32)

@[foreign: libmath]
struct W_MathTable {
	add   AddFn
	half  HalfFn
	store StoreFn
}

fn math_table() &W_MathTable $foreign libmath 'w_math_table_get'

fn main() {
	t := math_table()
	assert t.add(2, 3) == 5
	assert t.half(5.0) == 2.5
	x := i32(0)
	t.store(&x, 42)
	assert x == 42
	add := t.add
	assert add(-1, 1) == 0
}
