$import async
$import mem

fn bump(m async.Mutex, cell &void) {
	m.lock()
	p := &int(cell)
	*p = $to.<int>(cell) + 1
	m.unlock()
}

fn test_spawn_array_void_wait() {
	m := async.make_mutex()
	cell := mem.calloc(usize(1), usize(4))

	ts := []thread{}
	for _ in 0..8 {
		ts << spawn bump(m, cell)
	}
	ts.wait()
	assert $to.<int>(cell) == 8

	mem.free(cell)
	m.destroy()
}
