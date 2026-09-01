struct Pt {
	x int
}

fn main() {
	m := #[string]&Pt{}
	m['a'] = &Pt{x: 41}
	println(m['a'].x)
	p := m['a']
	println(p.x)
}
