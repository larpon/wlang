struct Box.<$T> {
	v $T
}

fn main() {
	a := [1]Box.<int>{init: Box.<int>{v: 3}}
	assert a[0].v == 3
	b := [2]Box.<string>{Box.<string>{v: 'a'}, Box.<string>{v: 'b'}}
	assert b[1].v == 'b'
	c := [1]Box.<Box.<int>>{init: Box.<Box.<int>>{v: Box.<int>{v: 7}}}
	assert c[0].v.v == 7
	println('ok')
}
