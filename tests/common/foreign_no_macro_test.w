$test {
	backends: c
}

libdecl :: $system_library 'libc'

$c libdecl {
	#include "@code.root/foreign_no_macro.h"
}

@[no_macro]
fn c_no_macro_negate(n i64) i64 $foreign libdecl 'no_macro_negate'

fn test_no_macro_calls_function_not_macro() {
	assert c_no_macro_negate(5) == -5
}
