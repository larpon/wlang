k :: 5

enum Enum {
	a = k + 1
}

fn main() {
	a :: Enum.a
	assert a == Enum.a
	// TODO: make this work: assert int(a) == 6
}
