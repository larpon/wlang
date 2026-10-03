$load './testloadasyncmod.w'

fn main() {
	assert wait_squares() == 4
	println('ok')
}
