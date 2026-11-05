libc :: $system_library 'libc'

fn rand() int $foreign libc

fn run() int {
	total := 0
	for i := 0; i < 200000; i++ {
		x := i
		y := x + 1
		z := y * 2
		px :: &x
		py :: &y
		pz :: &z
		r :: rand()
		total = total + (r & 1) + i - i
		_ := px
		_ := py
		_ := pz
	}
	return total
}

fn test_ffi_libc_loop_200k() {
	t :: run()
	assert t >= 0
	assert t <= 200000
}
