$import './test_modules/polybox' as polybox

struct Local {
	data &void
}

// A `$T` poly method on a struct declared in *this* file
pub fn (l Local) read() $T {
	return $to.<T>(l.data)
}

// A `$T` poly method on the builtin `any` struct (`any` is declared in `global` not in this file's scope)
pub fn (a any) to() $T {
	return $to.<T>(a.data)
}

// A, user defined, method on the builtin `any` struct
pub fn (a any) kind_name() string {
	return a.type.kind.str()
}

fn test_poly_method_explicit_type_args() {
	n := 42
	f := 1.5

	l := Local{data: &n}
	assert l.read.<int>() == 42

	a := any{type: $typeof(int), data: &n}
	assert a.to.<int>() == 42
	assert a.kind_name() == '.primitive'

	af := any{type: $typeof(f64), data: &f}
	assert af.to.<f64>() == 1.5

	// receiver struct declared in `$import`ed module
	wr := polybox.Wrap{data: &n}
	assert wr.to.<int>() == 42
	println('ok')
}
