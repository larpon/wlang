import w.asserts

fn test_rune_literal_scope_string_round_trip() {
	code_and_result := {
		'`a`':   '`a`'
		'`🌍`':  '`🌍`'
		'`\\n`': '`\\n`'
	}
	asserts.expect_scope_string(code_and_result)!
}
