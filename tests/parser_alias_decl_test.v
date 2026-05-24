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

fn test_alias_decl_fn_type_named_params_scope_string() {
	code_and_result := {
		'alias OnRef = fn(user_data &void) &void':                             'alias OnRef = fn (user_data &void) &void'
		'alias OnArr = fn(buf []int) int':                                     'alias OnArr = fn (buf []int) int'
		'alias OnFn  = fn(cb fn(&int) int) int':                               'alias OnFn = fn (cb fn (&int) int) int'
		'alias OnMix = fn(name &void, count int, cb fn() void) &void':         'alias OnMix = fn (name &void, count int, cb fn () void) &void'
		'alias AllocatorFn = fn (user_data &void, size u64, ptr &void) &void': 'alias AllocatorFn = fn (user_data &void, size u64, ptr &void) &void'
	}
	asserts.expect_scope_string(code_and_result)!
}
