$import async
$import mem

fn bump(wg async.WaitGroup, m async.Mutex, cell &void) {
	m.lock()
	p := &int(cell)
	*p = $to.<int>(cell) + 1
	m.unlock()
	wg.done()
}

fn test_spawn_detach() {
	wg := async.make_waitgroup()
	m := async.make_mutex()
	cell := mem.calloc(usize(1), usize(4))

	wg.add(i64(2))

	d := spawn bump(wg, m, cell)
	d.detach()

	spawn bump(wg, m, cell)

	wg.wait()
	assert $to.<int>(cell) == 2

	mem.free(cell)
	m.destroy()
	wg.destroy()
}
