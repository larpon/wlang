$import './test_modules/polybox' as polybox

struct Local.<$T> {
	v $T
}

fn test_poly_module_type_instance_str() {
	b := polybox.Box.<int>{v: 42}
	println(b)
	println(b.str())
	s := polybox.Box.<string>{v: 'hi'}
	println(s)
	l := Local.<int>{v: 7}
	println(l)
}
