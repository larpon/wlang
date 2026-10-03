fn probe() bool {
	a := context.@allocator
	return a.on_alloc == nil
}

fn test_infer_local_var_type() {
	assert probe() == false
}
