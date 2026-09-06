pub fn count_down(n int) int {
	if n <= 0 {
		return 0
	}
	return step(n, 1)
}

fn step(n int, by int) int {
	return count_down(n - by)
}

pub fn is_even(n int) bool {
	if n == 0 {
		return true
	}
	return is_odd(n - 1)
}

fn is_odd(n int) bool {
	if n == 0 {
		return false
	}
	return is_even(n - 1)
}
