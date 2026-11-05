struct Pt {
	x int
}

fn test_map_ref_struct_member_access() {
	m := #[string]&Pt{}
	m['a'] = &Pt{x: 41}
	println(m['a'].x)
	p :: m['a']
	println(p.x)
}
