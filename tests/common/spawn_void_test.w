$import async
$import mem

fn bump(m async.Mutex, cell &void) {
	m.lock()
	p := &int(cell)
	*p = $to.<int>(cell) + 1
	m.unlock()
}

fn test_spawn_void() {
	m := async.make_mutex()
	cell := mem.calloc(usize(1), usize(4))

	t :thread: spawn bump(m, cell)
	t.wait()
	assert $to.<int>(cell) == 1

	t2 := spawn bump(m, cell)
	t2.wait()
	assert $to.<int>(cell) == 2

	mem.free(cell)
	m.destroy()
}
