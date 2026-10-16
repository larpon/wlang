init_video :: 1 << 5

win_width :: 480

fn half_width(w int) int {
	return w / 2
}

fn do_stuff() bool {
	v1 := init_video * 2

	h_win := half_width(win_width)

	frame := 0

	for frame < 2 {
		frame++
		sleep(1)
	}

	return v1 > 32
}

fn test_comptime_const_use_in_run_fn_expr() {
	is_above_32 :: $run do_stuff()
	if is_above_32 {
		println('Above 32')
		assert true
	} else {
		println('Below 32')
		assert false
	}
}
