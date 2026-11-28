$test {
	backends: c
}

libdecl :: $system_library 'libc'

$c libdecl {
	#include "@code.root/foreign_asm_symbol.h"
}

fn c_negate(n i64) i64 $foreign libdecl 'w$negate'

fn test_foreign_symbol_that_is_no_c_identifier() {
	assert c_negate(5) == -5
}
