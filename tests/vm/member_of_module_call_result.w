$import strings
$import time

fn main() {
	assert strings.new_builder(8, context.temp_allocator).len == 0
	assert strings.new_builder(8, context.temp_allocator).cap >= 8
	assert time.unix_nanosecond(5, 7).nanosecond == 7
	assert time.unix_nanosecond(5, 7).unix() == 5
}
