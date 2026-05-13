k :: 7

struct St {
	x int = k
}

fn main() {
	s := St{}
	assert s.x == 7
}
