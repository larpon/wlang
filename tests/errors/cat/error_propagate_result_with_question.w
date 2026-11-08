fn fails() !int {
	return error('boom')
}

fn wrap() !int {
	return fails()? + 1
}

fn main() {
	println(wrap() or { 0 })
}
