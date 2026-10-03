struct Abcd.<$T> {}

fn iterators_array() []&Abcd.<$T> {
	return []&Abcd.<$T>{}
}

fn test_generic_fn_return_array_of_generic_struct() {
	a := iterators_array.<f64>()
	println(a)
	assert '${a}' == '[]'
}

fn iterators_chan() chan Abcd.<$T> {
	return chan Abcd.<$T>{}
}

fn test_generic_fn_return_chan_of_generic_struct() {
	a := iterators_chan.<f64>()
	// TODO: `a.str()`, `println(a)` of a `chan` ignore `str` method
	println(a.str())
	// NOTE: W uses a polymorphic struct instance `Abcd_f64` (V: `Abcd[f64]`)
	assert $typeof(a).name == 'chan Abcd_f64'
}

fn iterators_map() #[string]&Abcd.<$T> {
	return #[string]&Abcd.<$T>{}
}

fn test_generic_fn_return_map_of_generic_struct() {
	a := iterators_map.<f64>()
	println(a)
	// NOTE: W prints a map like its literal, `#{}` (V: `{}`)
	assert '${a}' == '#{}'
}

// NOTE: W has no test runner for `.w` files yet, `main` calls the tests in order
fn main() {
	test_generic_fn_return_array_of_generic_struct()
	test_generic_fn_return_chan_of_generic_struct()
	test_generic_fn_return_map_of_generic_struct()
}
