n :: 42

fn main() {
	s := '${n:5d}'@comptime
	println(s)
}
