struct Box.<$T> {
	v $T
}

struct Pair.<$K, $V> {
	k $K
	v $V
}

union Uni.<$T> {
	i $T
	f f64
}

enum En.<$T> {
	off
	on
}

struct PolyTypeFields {
	b Box.<int>
	p Pair.<string, f64>
	u Uni.<int>
	e En.<int> = .on
}

fn test_poly_field_in_dynamic_array() {
	hs := []PolyTypeFields{}
	hs << PolyTypeFields{b: Box.<int>{v: 1}, p: Pair.<string, f64>{k: 'a', v: 1.5}}
	assert hs.len == 1
	assert hs[0].b.v == 1
	assert hs[0].p.k == 'a'

	fa := [2]PolyTypeFields{}
	assert fa[0].b.v == 0
	assert fa[0].u.i == 0
	assert fa[1].e == .on

	hs2 := [PolyTypeFields{b: Box.<int>{v: 7}}]
	assert hs2[0].b.v == 7

	nested := []Box.<Box.<int>>{}
	assert nested.len == 0
}
