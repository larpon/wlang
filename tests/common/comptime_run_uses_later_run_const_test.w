fn two() int {
	return 2
}

fn four() int {
	return b * 2
}

c :: $run four()
b :: $run two()

fn ms(s f32) u64 {
	return u64(s * 1000.0)
}

seconds :: $if @d.never_set { 1.0 } $else { 2.5 }
millis :: $run ms(seconds)

fn test_comptime_run_uses_later_run_const() {
	assert c == 4
}

fn test_comptime_run_takes_constant_float_for_f32() {
	assert millis == 2500
}
