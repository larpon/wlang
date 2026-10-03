struct Registry {
	names #[string]int
}

fn (r &Registry) forget(name string) {
	r.names.delete(name)
}

fn test_map_delete_member_receiver() {
	r := &Registry{
		names: #[string]int{}
	}
	r.names['a'] = 1
	r.names['b'] = 2
	r.names.delete('a')
	assert 'a' !in r.names
	assert r.names.len == 1
	r.forget('b')
	assert 'b' !in r.names
	assert r.names.len == 0
}
