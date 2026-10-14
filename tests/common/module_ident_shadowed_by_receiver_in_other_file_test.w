$import mem
$import strconv
$import './test_modules/shadowrecvmod' as shadowrecvmod

fn test_module_ident_shadowed_by_receiver_in_other_file() {
	arena := mem.make_arena(cap: 65536)
	al :: arena.allocator()

	c :: shadowrecvmod.new_counter(2)
	assert c.bump() == 3
	assert c.as_str(al).len > 0
	assert strconv.f64_str(1.5, al).len > 0

	arena.free()
	assert arena.base == nil
}
