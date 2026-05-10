enum Other {
	a = 100
	b
}

enum My {
	explicit_100 = 100
	derived      = Other.a
	z            = .derived
}

fn main() {
	assert My.explicit_100 == My.derived
	assert My.derived == My.z
}
