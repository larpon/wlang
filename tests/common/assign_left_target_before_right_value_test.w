struct Node {
	x int
}

struct NodePool {
	items []Node
	calls []string
}

fn (p &NodePool) node_ref(i int) &Node {
	p.calls << 'node_ref'
	return &p.items[i]
}

fn (p &NodePool) value(x int) int {
	p.calls << 'value'
	return x
}

fn (p &NodePool) add(x int) int {
	p.items << Node{x: x}
	return int(p.items.len)
}

fn test_assign_calls_left_target_before_right_value() {
	p := &NodePool{}
	p.items << Node{x: 1}
	p.node_ref(0).x = p.value(5)
	assert p.calls == ['node_ref', 'value']
	assert p.items[0].x == 5
}

fn test_assign_through_ref_after_pool_grows() {
	p := &NodePool{
		items: []Node{cap: 1}
	}
	p.items << Node{x: 1}
	count := p.add(7)
	p.node_ref(0).x = count
	assert p.items[0].x == 2
	assert p.items[1].x == 7
}
