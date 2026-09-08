fn f(s string) int {
	a :[s.len]int: [1, 2, 3]
	return a.len
}

fn main() {
	println(f('abc'))
}
