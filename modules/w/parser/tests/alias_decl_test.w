$import mem

$load './parser_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_alias_decl_basic_scope_string() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert scope_string('alias UInt32 = u32', a) == 'alias UInt32 = u32'
}

fn test_alias_decl_fn_type_scope_string() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert scope_string('alias FnCbType = fn(&int) f32', a) == 'alias FnCbType = fn (&int) f32'
}

fn test_alias_decl_fn_type_named_params_scope_string() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert scope_string('alias OnRef = fn(user_data &void) &void', a) == 'alias OnRef = fn (user_data &void) &void'
	assert scope_string('alias OnArr = fn(buf []int) int', a) == 'alias OnArr = fn (buf []int) int'
	assert scope_string('alias OnFn  = fn(cb fn(&int) int) int', a) == 'alias OnFn = fn (cb fn (&int) int) int'
	assert scope_string('alias OnMix = fn(name &void, count int, cb fn()) &void', a) == 'alias OnMix = fn (name &void, count int, cb fn ()) &void'
	assert scope_string('alias AllocatorFn = fn (user_data &void, size u64, ptr &void) &void', a) == 'alias AllocatorFn = fn (user_data &void, size u64, ptr &void) &void'
}
