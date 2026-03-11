// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module asserts

import strings

pub struct ErrorMatch {
pub:
	error            string
	pass_at          f32
	enable_backtrace bool
}

pub fn expect_errors(tests map[string]ErrorMatch) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	mut i := 0
	mut last_tested := ''
	for k, v in tests {
		if v.pass_at < 1 {
			return error('\n[ERROR] very low pass threshold encountered. Did you mean "${100 * v.pass_at}" instead of "${v.pass_at}"?')
		}
		i++
		last_tested = k
		mut av, acl, facts := compile_code(k, enable_backtrace: v.enable_backtrace) or {
			match_percent := strings.levenshtein_distance_percentage(err.msg(), v.error)
			if match_percent >= v.pass_at {
				eprintln('[PASS] the error "${v.error}" passed at ${match_percent}')
				assert true
				if i == tests.len {
					return
				}
				continue
			}
			eprintln('\n[ERROR] (at compile time) the expected error:\n"${v.error}"\ndid not match close enough (got: ${match_percent}, want: ${v.pass_at}) to\n"${err.msg()}"')
			break
		}
		call_and_run(mut av, acl, facts) or {
			match_percent := strings.levenshtein_distance_percentage(err.msg(), v.error)
			if match_percent >= v.pass_at {
				eprintln('[PASS] the error "${v.error}" passed at ${match_percent}')
				assert true
				if i == tests.len {
					return
				}
				continue
			}
			eprintln('\n[ERROR] the expected error:\n"${v.error}"\ndid not match close enough (got: ${match_percent}, want: ${v.pass_at}) to\n"${err.msg()}"')
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
			break
		}
		eprintln('\n[ERROR] expected: "${k}" to fail with "${v.error}", but it did not')
		av.stack_dump()
		av.disassemble('${k}', acl.fun.chunk)
		assert false
	}
	eprintln('\n[ERROR] not all failed as expected, iterated ${i} of ${tests.len} tests, last tested was: "${last_tested}"')
	assert false
}
