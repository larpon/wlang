$import './test_modules/polybox' as polybox

fn test_poly_type_module() {
	b := polybox.Box.<int>{v: 42}
	assert b.v == 42
	assert b.get() == 42

	bs := polybox.Box.<string>{v: 'hi'}
	assert bs.get() == 'hi'
}
