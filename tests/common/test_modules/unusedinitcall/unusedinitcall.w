fn add(a int, b int) int {
	return a + b
}

fn must_not_run() int {
	$if @d.unused_init_panics {
		panic('an unreferenced module global must not be initialized')
	}
	return 0
}

pub used :: add(1, 2)

pub unused :: must_not_run()
