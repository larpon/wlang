$import mem

fn comp() int {
	p := mem.new.<int>()
	return *p + 42
}

c :: $run comp()

fn main() {
	assert c == 42
	q := mem.new.<int>()
	assert *q + 7 == 7
}
