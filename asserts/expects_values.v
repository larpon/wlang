// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module asserts

import w.bytecode as bc

pub fn expect_popped_value(tests map[string]bc.Value) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	for k, v in tests {
		mut av, acl, facts := compile_code(k)!

		// av.disassemble('${k}', acl.fun.chunk)

		call_and_run(mut av, acl, facts) or {
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
			return err
		}

		if av.stack_ip - 1 < 0 {
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
			return error('invalid stack access at ${av.stack_ip - 1}')
		}

		if av.stack[av.stack_ip - 1] != v {
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
		}
		assert av.stack_pop() == v, ' for "${k}"'
	}
}

pub fn expect_last_popped_value(tests map[string]bc.Value) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	for k, v in tests {
		mut av, acl, facts := compile_code(k)!
		call_and_run(mut av, acl, facts) or {
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
			return err
		}

		last_pop := av.stack_last_popped()
		if last_pop != v {
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
			dump(last_pop)
		}
		assert last_pop == v
	}
}
