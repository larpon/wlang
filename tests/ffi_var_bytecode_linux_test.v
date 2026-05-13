// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import w.asserts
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
