$test {
	os: linux
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w.bytecode
$import w.types

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_ffi_var_read_emits_read_ffi_var() {
	code := "libc :: \$system_library 'libc'\noptind :int: \$foreign libc\noptind"
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	ts := cpres.compiled.types_reg

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_ffi_var_read_emits_read_ffi_var ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 7

	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.read_ffi_var), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 6) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 1
	sym := ch.constants[const_offset + 0].as_ffi_symbol()
	assert sym.name == 'optind'
	assert sym.foreign.symbol == 'optind'
	assert ts.kind_of(sym.type) == .primitive
	assert ts.get(sym.type).data.prim.prim == .int
	assert ts.get(sym.foreign.type).data.ffi.ident == 'libc'
	assert !sym.is_fn(ts)
}

fn test_chunk_state_ffi_var_write_emits_write_ffi_var() {
	code := "libc :: \$system_library 'libc'\noptind :int: \$foreign libc\noptind = 7"
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_ffi_var_write_emits_write_ffi_var ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 11

	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 5, offset + 10) == [u8(bytecode.OpCode.write_ffi_var), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 2
	sym := ch.constants[const_offset + 0].as_ffi_symbol()
	assert sym.name == 'optind'
	assert sym.foreign.symbol == 'optind'
	assert !sym.is_fn(cpres.compiled.types_reg)
	assert is_value(ch.constants[const_offset + 1], 7)
}

fn test_chunk_state_ffi_var_read_then_write() {
	code := "libc :: \$system_library 'libc'\noptind :int: \$foreign libc\noptind = optind + 1"
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_ffi_var_read_then_write ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 17

	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.read_ffi_var), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 5, offset + 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 2)]
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.add)]
	assert ch.code.slice_view(offset + 11, offset + 16) == [u8(bytecode.OpCode.write_ffi_var), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 16, offset + 17) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 3
	write_sym :: ch.constants[const_offset + 0].as_ffi_symbol()
	read_sym :: ch.constants[const_offset + 1].as_ffi_symbol()
	assert write_sym.name == 'optind'
	assert read_sym.name == 'optind'
	assert write_sym.foreign.symbol == read_sym.foreign.symbol
	assert is_value(ch.constants[const_offset + 2], 1)
}

fn test_chunk_state_ffi_var_explicit_symbol() {
	code := "libc :: \$system_library 'libc'\nstdout :&void: \$foreign libc '__stdoutp'\nstdout"
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	const_offset :: context_init_constants_count(ch)

	assert ch.constants.len == const_offset + 1
	sym := ch.constants[const_offset + 0].as_ffi_symbol()
	assert sym.name == 'stdout'
	assert sym.foreign.symbol == '__stdoutp'
	assert !sym.is_fn(cpres.compiled.types_reg)
}

fn test_chunk_state_ffi_var_getter_form() {
	code := "libc :: \$system_library 'libc'\nerrno :int: \$foreign libc fn '__errno_location'\nerrno"
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	ts := cpres.compiled.types_reg

	const_offset :: context_init_constants_count(ch)

	assert ch.constants.len == const_offset + 1
	sym := ch.constants[const_offset + 0].as_ffi_symbol()
	assert sym.name == 'errno'
	assert sym.foreign.symbol == '__errno_location'
	assert sym.foreign.is_getter
	assert ts.kind_of(sym.type) == .primitive
	assert ts.get(sym.type).data.prim.prim == .int
	assert !sym.is_fn(ts)
}

fn test_ffi_var_getter_equality_distinguishes_getter_from_direct() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	ts := types.new_types(arena.allocator())
	defer {
		ts.free()
	}
	int_type := ts.add_primitive(.int)
	libc_type :: ts.add(types.TypeRec{
		kind: .ffi_lib
		data: types.TypeData{
			ffi: types.FFIData{
				ident: 'libc'
			}
		}
	})
	direct := bytecode.ffi_symbol_make_var(ts, 'x', int_type, types.Foreign{
		type:      libc_type
		symbol:    'x'
		is_getter: false
		lib:       'libc'
		is_system: true
	})
	getter := bytecode.ffi_symbol_make_var(ts, 'x', int_type, types.Foreign{
		type:      libc_type
		symbol:    'x'
		is_getter: true
		lib:       'libc'
		is_system: true
	})
	direct_val := bytecode.code_object_value(.ffi_symbol, &direct)
	getter_val := bytecode.code_object_value(.ffi_symbol, &getter)
	assert bytecode.value_eq(&direct_val, &direct_val)
	assert bytecode.value_eq(&getter_val, &getter_val)
	assert !bytecode.value_eq(&direct_val, &getter_val), 'getter and direct FFISymbols must not compare equal'
}
