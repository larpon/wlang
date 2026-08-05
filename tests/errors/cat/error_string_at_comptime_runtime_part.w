fn main() {
	x := 42
	s := 'x is ${x}'@comptime
	println(s)
}
