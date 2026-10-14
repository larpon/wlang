$import mem
$import './test_modules/strmarkermod' as strmarkermod

fn test_string_at_marker_in_module() {
	arena := mem.make_arena(cap: u64(4096))
	al := arena.allocator()

	s := strmarkermod.msg(7, al)
	assert s == 'value 7'
	assert arena.offset > u64(0)

	t := strmarkermod.Table{}
	assert t.slot.len == 8

	strmarkermod.fail(3) or {
		assert err.msg() == 'slot 3 of 8 is taken'
	}

	println(s)
	arena.free()
}
