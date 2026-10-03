$import strings

fn build() !string {
	sb := strings.new_builder(16)
	defer {
		sb.free()
	}
	sb.write_string('hi')
	return sb.clone()
}

fn make_it() string {
	return build() or { 'ERR' }
}

packed :: $run make_it()

fn test_comptime_run_defer_return_alias_method() {
	assert packed == 'hi'

	a := []u8{}
	a << u8(7)
	b := a.clone()
	assert b[0] == u8(7)

	s :: build() or { panic(err.msg()) }
	assert s == 'hi'
	println(packed)

	a.free()
	b.free()
}
