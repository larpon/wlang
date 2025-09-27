import w.asserts

fn test_scope_results() {
	code_and_result := {
		'5 + 5':  '(5 + 5)'
		'5 - 5':  '(5 - 5)'
		'5 * 5':  '(5 * 5)'
		'5 / 5':  '(5 / 5)'
		'5 > 5':  '(5 > 5)'
		'5 < 5':  '(5 < 5)'
		'5 == 5': '(5 == 5)'
		'5 != 5': '(5 != 5)'
	}
	asserts.expect_scope_string(code_and_result)!
}
