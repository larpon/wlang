$test {
	backends: c // TODO: too slow for the VM
}

$load './types_test_helpers.w'

fn test_alias_ref_to_primitive_target_types() {
	expect_types('alias RefInt = &int', [
		TypeCheck{ident: 'RefInt', expected_kind: .type_obj, expected_type_ident: 'RefInt', expected_type_desc: 'alias RefInt = &int'},
	])
	expect_types('alias RefU8 = &u8', [
		TypeCheck{ident: 'RefU8', expected_kind: .type_obj, expected_type_ident: 'RefU8', expected_type_desc: 'alias RefU8 = &u8'},
	])
	expect_types('alias RefChar = &char', [
		TypeCheck{ident: 'RefChar', expected_kind: .type_obj, expected_type_ident: 'RefChar', expected_type_desc: 'alias RefChar = &char'},
	])
	expect_types('alias RefF64 = &f64', [
		TypeCheck{ident: 'RefF64', expected_kind: .type_obj, expected_type_ident: 'RefF64', expected_type_desc: 'alias RefF64 = &f64'},
	])
	expect_types('alias RefVoid = &void', [
		TypeCheck{ident: 'RefVoid', expected_kind: .type_obj, expected_type_ident: 'RefVoid', expected_type_desc: 'alias RefVoid = &void'},
	])
	expect_types('alias RefRefInt = &&int', [
		TypeCheck{ident: 'RefRefInt', expected_kind: .type_obj, expected_type_ident: 'RefRefInt', expected_type_desc: 'alias RefRefInt = &&int'},
	])
}

fn test_alias_ref_to_primitive_var_keeps_alias_identity() {
	// NOTE: the self-hosted CAT keeps a var's alias type as a `tref` to the alias, the V CAT resolves it to the alias
	expect_types('alias RefU8 = &u8; w :RefU8: nil', [
		TypeCheck{ident: 'RefU8', expected_kind: .type_obj, expected_type_ident: 'RefU8', expected_type_desc: 'alias RefU8 = &u8'},
		TypeCheck{ident: 'w', expected_type_ident: 'RefU8', expected_hints: .const, expected_type_desc: 'tref(global.main.RefU8)'},
	])
	expect_types('alias RefInt = &int; p :RefInt: nil', [
		TypeCheck{ident: 'RefInt', expected_kind: .type_obj, expected_type_ident: 'RefInt', expected_type_desc: 'alias RefInt = &int'},
		TypeCheck{ident: 'p', expected_type_ident: 'RefInt', expected_hints: .const, expected_type_desc: 'tref(global.main.RefInt)'},
	])
}

fn test_alias_ref_to_primitive_as_fn_param_and_return() {
	expect_types('alias RefInt = &int; fn takes(p RefInt) {}', [
		TypeCheck{ident: 'RefInt', expected_kind: .type_obj, expected_type_ident: 'RefInt', expected_type_desc: 'alias RefInt = &int'},
		TypeCheck{ident: 'takes', expected_kind: .fn_obj, expected_type_ident: 'fn (p RefInt)', expected_type_desc: 'fn (p tref(global.main.RefInt))'},
	])
	expect_types('alias RefInt = &int; fn id(p RefInt) RefInt { return p }', [
		TypeCheck{ident: 'RefInt', expected_kind: .type_obj, expected_type_ident: 'RefInt', expected_type_desc: 'alias RefInt = &int'},
		TypeCheck{ident: 'id', expected_kind: .fn_obj, expected_type_ident: 'fn (p RefInt) RefInt', expected_type_desc: 'fn (p tref(global.main.RefInt)) tref(global.main.RefInt)'},
	])
}

fn test_alias_ref_to_primitive_as_struct_field() {
	expect_types('alias RefInt = &int; struct RefIntField { p RefInt }', [
		TypeCheck{ident: 'RefInt', expected_kind: .type_obj, expected_type_ident: 'RefInt', expected_type_desc: 'alias RefInt = &int'},
		TypeCheck{ident: 'RefIntField', expected_kind: .type_obj, expected_type_ident: 'RefIntField', expected_type_desc: 'struct global.main.RefIntField { p tref(global.main.RefInt) }'},
	])
}
