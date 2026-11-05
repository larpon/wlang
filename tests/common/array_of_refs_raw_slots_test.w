struct Node {
	v int
}

fn test_array_of_refs_raw_slots() {
	a := &Node{v: 1}
	b :: &Node{v: 2}
	nodes := [a, b]

	assert nodes.len == 2
	assert nodes.elem_size == $sizeof(usize)
	assert nodes[0].v == 1
	assert nodes[1].v == 2

	nodes[0].v = 42
	assert a.v == 42

	a.v = 7
	assert nodes[0].v == 7

	nodes << &Node{v: 3}
	assert nodes.len == 3
	assert nodes[2].v == 3

	assert nodes[0].v == 7
	assert nodes[1].v == 2
}
