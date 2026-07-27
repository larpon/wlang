fn main() {
	m := #{'a': u8(1), 'b': 300}
	println(m['a'] or { 0 })
}
