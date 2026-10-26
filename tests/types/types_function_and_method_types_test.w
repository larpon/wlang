alias FnCbType = fn (&int) f32

alias FnIntRInt = fn (int) int

alias FnIntIntRInt = fn (int, int) int

alias FnIntF64RBool = fn (int, f64) bool

alias FnRInt = fn () int

alias FnVoid = fn ()

alias FnStrRStr = fn (string) string

alias FnBoolRuneVoid = fn (bool, rune)

alias FnPtrIntRF32 = fn (&int) f32

alias FnPtrIntPtrF64RPtrVoid = fn (&int, &f64) &void

alias FnIntRPtrInt = fn (int) &int

struct St {
	cb FnCbType
}

struct St1f {
	f1 int
}

fn f0() {}

fn f1(a f64) {}

fn f2(callback fn (usize) &void) {}

fn f3(a f64) St1f {
	return St1f{f1: int(a)}
}

fn half(p &int) f32 {
	return f32(*p) / 2
}

fn test_function_types() {
	s0 := f0
	assert $typeof(s0).name == 'fn ()'
	s1 := f1
	assert $typeof(s1).name == 'fn (a f64)'
}

fn test_fn_type_expr_pointer_return() {
	s2 := f2
	assert $typeof(s2).name == 'fn (callback fn (usize) &void)'
}

// NOTE: `$typeof` of an alias is the `TypeInfo` of the alias target
fn test_fn_type_alias() {
	assert $typeof(FnCbType).name == 'fn (&int) f32'
	cb :FnCbType: nil
	assert $typeof(cb).name == 'fn (&int) f32'
	n := 3
	st := St{cb: half}
	assert $typeof(st.cb).name == 'fn (&int) f32'
	assert st.cb(&n) == 1.5
}

fn test_fn_type_alias_signatures() {
	assert $typeof(FnIntRInt).name == 'fn (int) int'
	assert $typeof(FnIntIntRInt).name == 'fn (int, int) int'
	assert $typeof(FnIntF64RBool).name == 'fn (int, f64) bool'
	assert $typeof(FnRInt).name == 'fn () int'
	assert $typeof(FnVoid).name == 'fn ()'
	assert $typeof(FnStrRStr).name == 'fn (string) string'
	assert $typeof(FnBoolRuneVoid).name == 'fn (bool, rune)'
	assert $typeof(FnPtrIntRF32).name == 'fn (&int) f32'
	assert $typeof(FnPtrIntPtrF64RPtrVoid).name == 'fn (&int, &f64) &void'
	assert $typeof(FnIntRPtrInt).name == 'fn (int) &int'
}

fn test_method_types() {
	s := f3(1.0)
	assert $typeof(s).name == 'St1f'
	assert s.f1 == 1
}
