$import './test_modules/polybox' as polybox

struct Local.<$T> {
	v $T
}

fn main() {
	b := polybox.Box.<int>{v: 42}
	println(b)
	println(b.str())
	s := polybox.Box.<string>{v: 'hi'}
	println(s)
	l := Local.<int>{v: 7}
	println(l)
}
