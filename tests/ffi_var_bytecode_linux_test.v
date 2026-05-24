// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import w.asserts { ErrorMatch }
import w.bytecode { FFISymbol, OpCode, Value }
import w.types

fn test_chunk_state_ffi_var_read_emits_read_ffi_var() {
	$if linux {
		code := "libc :: \$system_library 'libc'\noptind :int: \$foreign libc\noptind"
		_, acl, _ := asserts.compile_code(code)!

		// av.disassemble('${@FN}', acl.fun.chunk)

		assert acl.fun.chunk.code.len == 7

		// 0000
		assert acl.fun.chunk.code[0..5] == [u8(OpCode.read_ffi_var), 0, 0, 0, 0]
		// 0005
		assert acl.fun.chunk.code[5..6] == [u8(OpCode.pop)]
		// 0006
		assert acl.fun.chunk.code[6..7] == [u8(OpCode.return)]

		assert acl.fun.chunk.constants.len == 1
		sym := acl.fun.chunk.constants[0] as FFISymbol
		assert sym.name == 'optind'
		assert sym.foreign.symbol == 'optind'
		assert sym.type is types.Primitive
		assert (sym.type as types.Primitive).type == .int
		assert (sym.foreign.type as types.FFILib).lib == 'libc'
		assert !sym.is_fn()
	}
}

fn test_chunk_state_ffi_var_write_emits_write_ffi_var() {
	$if linux {
		code := "libc :: \$system_library 'libc'\noptind :int: \$foreign libc\noptind = 7"
		_, acl, _ := asserts.compile_code(code)!

		// av.disassemble('${@FN}', acl.fun.chunk)

		assert acl.fun.chunk.code.len == 11

		// 0000
		assert acl.fun.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 1]
		// 0005
		assert acl.fun.chunk.code[5..10] == [u8(OpCode.write_ffi_var), 0, 0, 0, 0]
		// 0010
		assert acl.fun.chunk.code[10..11] == [u8(OpCode.return)]

		assert acl.fun.chunk.constants.len == 2
		sym := acl.fun.chunk.constants[0] as FFISymbol
		assert sym.name == 'optind'
		assert sym.foreign.symbol == 'optind'
		assert !sym.is_fn()
		assert acl.fun.chunk.constants[1] == Value(7)
	}
}

fn test_chunk_state_ffi_var_read_then_write() {
	$if linux {
		code := "libc :: \$system_library 'libc'\noptind :int: \$foreign libc\noptind = optind + 1"
		_, acl, _ := asserts.compile_code(code)!

		// av.disassemble('${@FN}', acl.fun.chunk)

		assert acl.fun.chunk.code.len == 17

		// 0000
		assert acl.fun.chunk.code[0..5] == [u8(OpCode.read_ffi_var), 0, 0, 0, 1]
		// 0005
		assert acl.fun.chunk.code[5..10] == [u8(OpCode.constant), 0, 0, 0, 2]
		// 0010
		assert acl.fun.chunk.code[10..11] == [u8(OpCode.add)]
		// 0011
		assert acl.fun.chunk.code[11..16] == [u8(OpCode.write_ffi_var), 0, 0, 0, 0]
		// 0016
		assert acl.fun.chunk.code[16..17] == [u8(OpCode.return)]

		assert acl.fun.chunk.constants.len == 3
		write_sym := acl.fun.chunk.constants[0] as FFISymbol
		read_sym := acl.fun.chunk.constants[1] as FFISymbol
		assert write_sym.name == 'optind'
		assert read_sym.name == 'optind'
		assert write_sym.foreign.symbol == read_sym.foreign.symbol
		assert acl.fun.chunk.constants[2] == Value(1)
	}
}

fn test_chunk_state_ffi_var_explicit_symbol() {
	$if linux {
		code := "libc :: \$system_library 'libc'\nstdout :&void: \$foreign libc '__stdoutp'\nstdout"
		_, acl, _ := asserts.compile_code(code)!

		assert acl.fun.chunk.constants.len == 1
		sym := acl.fun.chunk.constants[0] as FFISymbol
		assert sym.name == 'stdout'
		assert sym.foreign.symbol == '__stdoutp'
		assert !sym.is_fn()
	}
}

fn test_chunk_state_ffi_var_getter_form() {
	$if linux {
		code := "libc :: \$system_library 'libc'\nerrno :int: \$foreign libc fn '__errno_location'\nerrno"
		_, acl, _ := asserts.compile_code(code)!

		assert acl.fun.chunk.constants.len == 1
		sym := acl.fun.chunk.constants[0] as FFISymbol
		assert sym.name == 'errno'
		assert sym.foreign.symbol == '__errno_location'
		assert sym.foreign.is_getter
		assert sym.type is types.Primitive
		assert (sym.type as types.Primitive).type == .int
		assert !sym.is_fn()
	}
}

fn test_chunk_state_ffi_var_getter_form_requires_symbol() {
	$if linux {
		code := "libc :: \$system_library 'libc'\nerrno :int: \$foreign libc fn\n"
		_, _, _ := asserts.compile_code(code) or {
			assert err.msg().contains('requires an explicit symbol naming')
			return
		}
		assert false, '${@FN}: expected `\$foreign libc fn` with no symbol to fail to compile'
	}
}

fn test_ffi_var_getter_rejects_ref_type() {
	$if linux {
		asserts.expect_errors({
			"libc :: \$system_library 'libc'\nerrno :&int: \$foreign libc fn '__errno_location'\nerrno": ErrorMatch{
				error:   '(types.v:822) `\$foreign libc fn \'__errno_location\'` for "errno": getter vars must be a non-reference primitive type, got "&int"'
				pass_at: 90
			}
		})!
	}
}

fn test_ffi_var_getter_rejects_struct_type() {
	$if linux {
		asserts.expect_errors({
			"libc :: \$system_library 'libc'\nstruct Point { x int; y int }\np :Point: \$foreign libc fn 'get_point'\np": ErrorMatch{
				error:   '(types.v:825) `\$foreign libc fn \'get_point\'` for "p": getter vars must be a primitive type (int, u32, f64, ...), got "Point"'
				pass_at: 90
			}
		})!
	}
}

fn test_ffi_var_getter_equality_distinguishes_getter_from_direct() {
	direct := FFISymbol.make_var('x', types.Primitive{ type: .int }, types.Foreign{
		type:      types.FFILib{
			lib:  'libc'
			type: .system
		}
		symbol:    'x'
		is_getter: false
	})
	getter := FFISymbol.make_var('x', types.Primitive{ type: .int }, types.Foreign{
		type:      types.FFILib{
			lib:  'libc'
			type: .system
		}
		symbol:    'x'
		is_getter: true
	})
	assert Value(direct).eq(Value(direct)) == Value(true)
	assert Value(getter).eq(Value(getter)) == Value(true)
	assert Value(direct).eq(Value(getter)) == Value(false), 'getter and direct FFISymbols must not compare equal'
}
