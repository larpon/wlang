fn elements() u8 {
	return 2
}

ne :: $run elements()

fn (fs [ne]int) make_zero() [ne]int {
	return [ne]int{}
}

fn main() {
	a := [ne]int{10, 20}
	b := a.make_zero()
	assert b.len == 2
	assert b[0] == 0
	assert b[1] == 0
}
