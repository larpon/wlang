$import mem

struct Counter {
	n int
}

fn new_counter() fn () int {
	c := &Counter{}
	return fn [c]() int {
		c.n++
		return c.n
	}
}

fn incrementer(c &Counter, by int) fn () {
	return fn [c, by]() {
		c.n += by
	}
}

fn test_ref_to_local_struct() {
	c := Counter{}
	p := &c
	inc := fn [p]() {
		p.n++
	}
	inc()
	inc()
	assert c.n == 2
	c.n = 10
	inc()
	assert c.n == 11
}

fn test_ref_to_local_int() {
	x := 5
	px := &x
	add := fn [px](d int) {
		*px += d
	}
	add(10)
	add(1)
	assert x == 16
}

fn test_heap_ref_outlives_its_fn() {
	next := new_counter()
	next()
	next()
	assert next() == 3
	other := new_counter()
	assert other() == 1
	assert next() == 4
}

fn test_ref_param_shared_by_closures() {
	c := &Counter{}
	by_one := incrementer(c, 1)
	by_ten := incrementer(c, 10)
	by_one()
	by_ten()
	by_one()
	assert c.n == 12
	mem.free(c)
}

fn test_ref_to_array() {
	arr := [1, 2]
	pa := &arr
	push := fn [pa](v int) {
		pa << v
	}
	push(3)
	push(4)
	assert arr == [1, 2, 3, 4]
	arr.free()
}
