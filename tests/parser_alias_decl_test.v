import w.asserts

fn test_alias_decl_basic_scope_string() {
	code_and_result := {
		'alias UInt32 = u32': 'alias UInt32 = u32'
	}
	asserts.expect_scope_string(code_and_result)!
}
