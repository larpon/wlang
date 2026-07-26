struct Pt {
	x int
}

fn main() {
	m := #[string]Pt{}
	m['a'] = Pt{x: 1}
	v := m['a'] or { panic('no') }
	println(v.x)
	w := m['missing'] or { Pt{x: -1} }
	println(w.x)

	n := #[string]int{}
	n['one'] = 1
	println(n['one'] or { 0 })
	println(n['two'] or { -2 })

	s := #[int]string{}
	s[7] = 'seven'
	t := s[7] or { 'none' }
	u := s[8] or { 'none' }
	println('${t} ${u}')
}
