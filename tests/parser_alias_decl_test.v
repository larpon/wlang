import w.asserts

fn test_alias_decl_basic_scope_string() {
	code_and_result := {
		'alias UInt32 = u32': 'alias UInt32 = u32'
	}
	asserts.expect_scope_string(code_and_result)!
}

fn test_alias_decl_fn_type_scope_string() {
	code_and_result := {
		'alias FnCbType = fn(&int) f32': 'alias FnCbType = fn (&int) f32'
	}
	asserts.expect_scope_string(code_and_result)!
}
