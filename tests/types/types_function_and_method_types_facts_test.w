$test {
	backends: c // TODO: too slow for the VM
}

$load './types_test_helpers.w'

fn test_function_types() {
	expect_types('fn f1() {}; s := f1', [
		TypeCheck{ident: 'f1', expected_kind: .fn_obj, expected_type_ident: 'fn ()', expected_type_desc: 'fn ()'},
		TypeCheck{ident: 's', expected_type_ident: 'fn ()', expected_hints: .zero, expected_type_desc: 'fn ()'},
	])
	expect_types('fn f1(a f64) {}; s := f1', [
		TypeCheck{ident: 'f1', expected_kind: .fn_obj, expected_type_ident: 'fn (a f64)', expected_type_desc: 'fn (a f64)'},
		TypeCheck{ident: 's', expected_type_ident: 'fn (a f64)', expected_hints: .zero, expected_type_desc: 'fn (a f64)'},
	])
}

fn test_fn_type_expr_pointer_return() {
	// a pointer return type in a fn type expression (`callback fn(usize) &void`) parses
	expect_types('fn f1(callback fn(usize) &void) {}', [
		TypeCheck{ident: 'f1', expected_kind: .fn_obj, expected_type_ident: 'fn (callback fn (usize) &void)', expected_type_desc: 'fn (callback fn (usize) &void)'},
	])
}

fn test_fn_type_alias() {
	// NOTE: CAT keeps var alias type as `tref` to the alias
	expect_types('alias FnCbType = fn(&int) f32', [
		TypeCheck{ident: 'FnCbType', expected_kind: .type_obj, expected_type_ident: 'FnCbType', expected_type_desc: 'alias FnCbType = fn (&int) f32'},
	])
	expect_types('alias FnCbType = fn(&int) f32; cb :FnCbType: nil', [
		TypeCheck{ident: 'FnCbType', expected_kind: .type_obj, expected_type_ident: 'FnCbType', expected_type_desc: 'alias FnCbType = fn (&int) f32'},
		TypeCheck{ident: 'cb', expected_type_ident: 'FnCbType', expected_hints: .const, expected_type_desc: 'tref(global.main.FnCbType)'},
	])
	expect_types('alias FnCbType = fn(&int) f32; struct St { cb FnCbType }', [
		TypeCheck{ident: 'FnCbType', expected_kind: .type_obj, expected_type_ident: 'FnCbType', expected_type_desc: 'alias FnCbType = fn (&int) f32'},
		TypeCheck{ident: 'St', expected_kind: .type_obj, expected_type_ident: 'St', expected_type_desc: 'struct global.main.St { cb tref(global.main.FnCbType) }'},
	])
}

fn test_fn_type_alias_signatures() {
	expect_types('alias FnIntRInt = fn(int) int', [
		TypeCheck{ident: 'FnIntRInt', expected_kind: .type_obj, expected_type_ident: 'FnIntRInt', expected_type_desc: 'alias FnIntRInt = fn (int) int'},
	])
	expect_types('alias FnIntIntRInt = fn(int, int) int', [
		TypeCheck{ident: 'FnIntIntRInt', expected_kind: .type_obj, expected_type_ident: 'FnIntIntRInt', expected_type_desc: 'alias FnIntIntRInt = fn (int, int) int'},
	])
	expect_types('alias FnIntF64RBool = fn(int, f64) bool', [
		TypeCheck{ident: 'FnIntF64RBool', expected_kind: .type_obj, expected_type_ident: 'FnIntF64RBool', expected_type_desc: 'alias FnIntF64RBool = fn (int, f64) bool'},
	])
	expect_types('alias FnRInt = fn() int', [
		TypeCheck{ident: 'FnRInt', expected_kind: .type_obj, expected_type_ident: 'FnRInt', expected_type_desc: 'alias FnRInt = fn () int'},
	])
	expect_types('alias FnVoid = fn()', [
		TypeCheck{ident: 'FnVoid', expected_kind: .type_obj, expected_type_ident: 'FnVoid', expected_type_desc: 'alias FnVoid = fn ()'},
	])
	expect_types('alias FnStrRStr = fn(string) string', [
		TypeCheck{ident: 'FnStrRStr', expected_kind: .type_obj, expected_type_ident: 'FnStrRStr', expected_type_desc: 'alias FnStrRStr = fn (string) string'},
	])
	expect_types('alias FnBoolRuneVoid = fn(bool, rune)', [
		TypeCheck{ident: 'FnBoolRuneVoid', expected_kind: .type_obj, expected_type_ident: 'FnBoolRuneVoid', expected_type_desc: 'alias FnBoolRuneVoid = fn (bool, rune)'},
	])
	expect_types('alias FnPtrIntRF32 = fn(&int) f32', [
		TypeCheck{ident: 'FnPtrIntRF32', expected_kind: .type_obj, expected_type_ident: 'FnPtrIntRF32', expected_type_desc: 'alias FnPtrIntRF32 = fn (&int) f32'},
	])
	expect_types('alias FnPtrIntPtrF64RPtrVoid = fn(&int, &f64) &void', [
		TypeCheck{ident: 'FnPtrIntPtrF64RPtrVoid', expected_kind: .type_obj, expected_type_ident: 'FnPtrIntPtrF64RPtrVoid', expected_type_desc: 'alias FnPtrIntPtrF64RPtrVoid = fn (&int, &f64) &void'},
	])
	expect_types('alias FnIntRPtrInt = fn(int) &int', [
		TypeCheck{ident: 'FnIntRPtrInt', expected_kind: .type_obj, expected_type_ident: 'FnIntRPtrInt', expected_type_desc: 'alias FnIntRPtrInt = fn (int) &int'},
	])
}

fn test_method_types() {
	expect_types('struct St1f{ f1 int }; fn f1(a f64) St1f { return St1f{} }; s := f1(1.0)', [
		TypeCheck{ident: 'f1', expected_kind: .fn_obj, expected_type_ident: 'fn (a f64) St1f', expected_type_desc: 'fn (a f64) tref(global.main.St1f)'},
		TypeCheck{ident: 's', expected_type_ident: 'St1f', expected_hints: .zero, expected_type_desc: 'struct global.main.St1f { f1 int }'},
	])
}
