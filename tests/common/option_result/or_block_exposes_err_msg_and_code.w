fn can_error() !int {
	return 5
}

fn main() {
	n :: can_error() or {
		c :: err.code
		m :: err.msg()
		c
	}
	assert n == 5
}
