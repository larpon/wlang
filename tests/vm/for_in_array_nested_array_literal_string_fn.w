fn pair(x string) string {
	inner := [x, x]
	return inner[0] + inner[1]
}

fn main() {
	s := ""
	for x in ["a", "b", "c"] {
		y := x
		inner := [y, y]
		s += inner[0] + inner[1]
		s += pair(x)
	}
	assert s == "aaaabbbbcccc"
	println(s)
}
