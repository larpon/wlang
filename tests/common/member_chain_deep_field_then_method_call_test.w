struct Leaf {
	v int
}

fn (l Leaf) bump(by int) int {
	return l.v + by
}

struct LeafBranch {
	leaf Leaf
}

struct Outer {
	h LeafBranch
}

fn test_member_chain_deep_field_then_method_call() {
	o := Outer{h: LeafBranch{leaf: Leaf{v: 5}}}
	assert o.h.leaf.bump(7) == 12
	assert o.h.leaf.bump(0) == 5
}
