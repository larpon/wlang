struct Leaf {
	v int
}

fn (l Leaf) sum_with(extra int) int {
	return l.v + extra
}

struct Lv1 {
	leaf Leaf
}

struct Lv2 {
	l1 Lv1
}

struct Lv3 {
	l2 Lv2
}

struct Lv4 {
	l3 Lv3
}

fn test_member_chain_deep_field_then_method() {
	root := Lv4{l3: Lv3{l2: Lv2{l1: Lv1{leaf: Leaf{v: 41}}}}}

	// Pure field walk of depth 5.
	assert root.l3.l2.l1.leaf.v == 41

	// Field walk of depth 4 ending in a method call.
	assert root.l3.l2.l1.leaf.sum_with(1) == 42
}
