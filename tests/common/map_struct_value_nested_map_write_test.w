struct Tmpl {
	baked #[string]string
}

struct Outer {
	inner #[string]Tmpl
}

fn test_nested_map_write() {
	m := #[string]Tmpl{}
	m['a'] = Tmpl{}
	m['a'].baked['x'] = 'y'
	m['a'].baked['z'] = 'w'
	assert m['a'].baked.len == 2
	assert m['a'].baked['x'] == 'y'
	k := 'a'
	m[k].baked['k'] = 'v'
	assert m[k].baked.len == 3
}

fn test_nested_map_in_and_delete() {
	m := #[string]Tmpl{}
	m['a'] = Tmpl{}
	m['a'].baked['x'] = 'y'
	assert 'x' in m['a'].baked
	assert 'q' !in m['a'].baked
	m['a'].baked.delete('x')
	assert m['a'].baked.len == 0
	assert 'x' !in m['a'].baked
}

fn test_two_map_levels() {
	o := #[string]Outer{}
	o['p'] = Outer{}
	o['p'].inner['q'] = Tmpl{}
	o['p'].inner['q'].baked['r'] = 's'
	assert o['p'].inner['q'].baked['r'] == 's'
}
