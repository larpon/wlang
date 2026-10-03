pub second :: 1000

pub struct Clock {
	second int
}

pub fn scaled(n int) int {
	return n * second
}
