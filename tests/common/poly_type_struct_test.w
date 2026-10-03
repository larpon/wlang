struct Box.<$T> {
	v $T
}

struct Pair.<$K, $V> {
	key   $K
	value $V
}

union Either.<$T> {
	ok  $T
	err int
}

struct Buf.<$N int, $T> {
	data [N]T
	len  int
}

fn test_poly_type_struct() {
	b := Box.<int>{v: 42}
	assert b.v == 42
	bs := Box.<string>{v: 'hi'}
	assert bs.v == 'hi'

	p := Pair.<string, f64>{key: 'pi', value: 3.14}
	assert p.key == 'pi'
	assert p.value == 3.14

	bb := Box.<Box.<int>>{v: Box.<int>{v: 7}}
	assert bb.v.v == 7

	h := &Box.<int>{v: 5}
	assert h.v == 5

	x :Box.<int>: b
	assert x.v == 42

	e := Either.<int>{ok: 9}
	assert e.ok == 9

	buf := Buf.<3, int>{len: 0}
	assert buf.len == 0
	assert buf.data[0] == 0
	assert buf.data[2] == 0
}
