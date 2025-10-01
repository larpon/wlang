import w.asserts

fn test_scope_results() {
	code_and_result := {
		'[1, 2, 3]':                  '([1, 2, 3])'
		'[1.0, 2.0, 3.0]':            '([1.0, 2.0, 3.0])'
		'[true, false, true, false]': '([true, false, true, false])'
		'[1 + 2, 2 + 3, 3 + 3]':      '([(1 + 2), (2 + 3), (3 + 3)])'
	}
	asserts.expect_scope_string(code_and_result)!
}
