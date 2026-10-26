$test {
	backends: c // TODO: too slow for the VM
}

$load './types_test_helpers.w'

// TODO: methods are stored in the struct scope (as fn type objects), not in the struct type, add checks for them
fn test_struct_types() {
	// NOTE: the self-hosted CAT keeps the type of `a :: T{}` as a `tref` to `T`, the V CAT resolves it to the struct
	expect_types('struct St {}; a :: St{}', [
		TypeCheck{ident: 'a', expected_type_ident: 'St', expected_hints: .const, expected_type_desc: 'tref(global.main.St)'},
		TypeCheck{ident: 'St', expected_kind: .type_obj, expected_type_ident: 'St', expected_type_desc: 'struct global.main.St { }'},
	])
	expect_types('struct St1f { f1 int }; a :: St1f{}', [
		TypeCheck{ident: 'a', expected_type_ident: 'St1f', expected_hints: .const, expected_type_desc: 'tref(global.main.St1f)'},
		TypeCheck{ident: 'St1f', expected_kind: .type_obj, expected_type_ident: 'St1f', expected_type_desc: 'struct global.main.St1f { f1 int }'},
	])
	expect_types('struct St2f { f1 int; f2 f64 }; a :: St2f{}', [
		TypeCheck{ident: 'a', expected_type_ident: 'St2f', expected_hints: .const, expected_type_desc: 'tref(global.main.St2f)'},
		TypeCheck{ident: 'St2f', expected_kind: .type_obj, expected_type_ident: 'St2f', expected_type_desc: 'struct global.main.St2f { f1 int f2 f64 }'},
	])

	// the methods are called so they are not removed as unused
	expect_types('struct St1m {}; fn (s St1m) m1() {}; a :: St1m{}; a.m1()', [
		TypeCheck{ident: 'a', expected_type_ident: 'St1m', expected_hints: .const, expected_type_desc: 'tref(global.main.St1m)'},
		TypeCheck{ident: 'St1m', expected_kind: .type_obj, expected_type_ident: 'St1m', expected_type_desc: 'struct global.main.St1m { }'},
	])
	expect_types('struct St1m1r {}; fn (s St1m1r) m1r() int { return 0 }; a :: St1m1r{}; a.m1r()', [
		TypeCheck{ident: 'a', expected_type_ident: 'St1m1r', expected_hints: .const, expected_type_desc: 'tref(global.main.St1m1r)'},
		TypeCheck{ident: 'St1m1r', expected_kind: .type_obj, expected_type_ident: 'St1m1r', expected_type_desc: 'struct global.main.St1m1r { }'},
	])
	expect_types('struct St2m {}; fn (s St2m) m1() { return 0 }; fn (s St2m) m2() { return 0 }; a :: St2m{}; a.m1(); a.m2()', [
		TypeCheck{ident: 'a', expected_type_ident: 'St2m', expected_hints: .const, expected_type_desc: 'tref(global.main.St2m)'},
		TypeCheck{ident: 'St2m', expected_kind: .type_obj, expected_type_ident: 'St2m', expected_type_desc: 'struct global.main.St2m { }'},
	])
	expect_types('struct St1f1m { f1 f64 }; fn (s St1f1m) m1() {}; a :: St1f1m{}; a.m1()', [
		TypeCheck{ident: 'a', expected_type_ident: 'St1f1m', expected_hints: .const, expected_type_desc: 'tref(global.main.St1f1m)'},
		TypeCheck{ident: 'St1f1m', expected_kind: .type_obj, expected_type_ident: 'St1f1m', expected_type_desc: 'struct global.main.St1f1m { f1 f64 }'},
	])
}
