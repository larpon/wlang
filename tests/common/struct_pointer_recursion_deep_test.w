struct Node {
	v    int
	next &Node
}

struct AA {
	b  &BB
	va int
}

struct BB {
	a  &AA
	vb int
}

fn test_struct_pointer_recursion_deep() {
	c :: &Node{v: 3, next: nil}
	b :: &Node{v: 2, next: c}
	a :: &Node{v: 1, next: b}
	assert a.v == 1
	assert a.next.v == 2
	assert a.next.next.v == 3

	bb := &BB{a: nil, vb: 7}
	aa := &AA{b: bb, va: 3}
	bb.a = aa
	assert aa.va == 3
	assert aa.b.vb == 7
	assert aa.b.a.va == 3
	assert aa.b.a.b.vb == 7

	println('ok')
}
