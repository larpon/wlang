struct Box {
	v int
}

fn (b Box) doubled() int {
	return b.v * 2
}

fn test_method_call_on_group_expr_receiver() {
	b :: Box{v: 7}
	assert (b).doubled() == 14
	assert (b).v == 7

	arr :: [1, 2, 3]
	assert (arr).len == 3
	assert ((arr)).len == 3
	s :: 'hi'
	assert (s).len == 2
}
