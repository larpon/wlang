fn error(msg string) int {
	return int(msg.len)
}

fn main() {
	println('${error('hi')}')
}
