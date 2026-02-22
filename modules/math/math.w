$load './pi.w'

fn abs(num f64) f64 {
	if num < 0 {
		return -num
	} else {
		return num
	}
}
