struct Pt {
	x int
}

fn show(p Pt) {
	println(p)
	println(&p)
	println([p.x, 2])
}

fn seven() int {
	p := Pt{
		x: 7
	}
	show(p)
	println(p.x)
	println('s')
	return p.x
}

seven_ct :: $run seven()

fn test_comptime_run_fn_with_println() {
	assert seven_ct == 7
}
