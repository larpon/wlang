import w.vm { OpCode, Value }
import w.asserts

fn test_vm_state() {
	vm_t_1()!
	vm_t_2()!
	vm_t_3()!
	vm_t_4()!
}

// fn test_results() {
// 	// code_and_result := {
// 	// 	'[1, 2, 3][0]': Value(1) // TODO: <- add some fn test
// 	// }
// 	// asserts.expect_last_popped_value(code_and_result)!
// }

fn vm_t_1() ! {
	code := 'fn a() int { return 5 + 10 }'
	mut av, af, ac := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]

	// 0002
	// NOTE: the .pop is here because that is how it looks in Monkey lang
	// it is "shoehorned" in via `ast.FnDeclStmt {}` in `compiler_stmt.v` in `Compiler.stmt/1`.
	assert af.chunk.code[2..3] == [u8(OpCode.pop)]
	// 0003
	assert af.chunk.code[3..4] == [u8(OpCode.return)]

	mut bv, mut bf, bc := asserts.compile_code('return 5 + 10')!
	{
		bf.name = 'a' // TODO: FIXME: this is messy and a shoehorn...

		// bv.disassemble('${@FN} ==\n== ${bc.source}', bf.chunk)
		// dump(bf.chunk.code)

		assert bf.chunk.code.len == 6

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..4] == [u8(OpCode.constant), 1]
		// 0004
		assert bf.chunk.code[4..5] == [u8(OpCode.add)]
		// 0005
		assert bf.chunk.code[5..6] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == Value(5)
		assert bf.chunk.constants[1] == Value(10)
	}

	assert af.chunk.constants.len == 1
	assert af.chunk.constants[0] as vm.Fn == bf

	asserts.call_and_run(mut av, af, ac)!

	assert av.stack_last_popped() as vm.Fn == bf
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_t_2() ! {
	code := 'fn a() { 5 + 10 }'
	mut av, af, ac := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]

	// 0002
	// NOTE: the .pop is here because that is how it looks in Monkey lang
	// it is "shoehorned" in via `ast.FnDeclStmt {}` in `compiler_stmt.v` in `Compiler.stmt/1`.
	assert af.chunk.code[2..3] == [u8(OpCode.pop)]
	// 0003
	assert af.chunk.code[3..4] == [u8(OpCode.return)]

	mut bv, mut bf, bc := asserts.compile_code('5 + 10')!
	{
		bf.name = 'a' // TODO: FIXME: this is messy and a shoehorn...

		// bv.disassemble('${@FN} ==\n== ${bc.source}', bf.chunk)
		// dump(bf.chunk.code)

		assert bf.chunk.code.len == 7

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..4] == [u8(OpCode.constant), 1]
		// 0004
		assert bf.chunk.code[4..5] == [u8(OpCode.add)]
		// 0005
		assert bf.chunk.code[5..6] == [u8(OpCode.pop)]
		// 0006
		assert bf.chunk.code[6..7] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == Value(5)
		assert bf.chunk.constants[1] == Value(10)
	}

	assert af.chunk.constants.len == 1
	assert af.chunk.constants[0] as vm.Fn == bf

	asserts.call_and_run(mut av, af, ac)!

	assert av.stack_last_popped() as vm.Fn == bf
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_t_3() ! {
	code := 'fn a() { 1; 2 }'
	mut av, af, ac := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]

	// 0002
	// NOTE: the .pop is here because that is how it looks in Monkey lang
	// it is "shoehorned" in via `ast.FnDeclStmt {}` in `compiler_stmt.v` in `Compiler.stmt/1`.
	assert af.chunk.code[2..3] == [u8(OpCode.pop)]
	// 0003
	assert af.chunk.code[3..4] == [u8(OpCode.return)]

	mut bv, mut bf, bc := asserts.compile_code('1; 2')!
	{
		bf.name = 'a' // TODO: FIXME: this is messy and a shoehorn...

		// bv.disassemble('${@FN} ==\n== ${bc.source}', bf.chunk)
		// dump(bf.chunk.code)

		assert bf.chunk.code.len == 7

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.pop)]
		// 0003
		assert bf.chunk.code[3..5] == [u8(OpCode.constant), 1]
		// 0005
		assert bf.chunk.code[5..6] == [u8(OpCode.pop)]
		// 0006
		assert bf.chunk.code[6..7] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == Value(1)
		assert bf.chunk.constants[1] == Value(2)
	}

	assert af.chunk.constants.len == 1
	assert af.chunk.constants[0] as vm.Fn == bf

	asserts.call_and_run(mut av, af, ac)!

	assert av.stack_last_popped() as vm.Fn == bf
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_t_4() ! {
	code := 'fn a() {}'
	mut av, af, ac := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]

	// 0002
	// NOTE: the .pop is here because that is how it looks in Monkey lang
	// it is "shoehorned" in via `ast.FnDeclStmt {}` in `compiler_stmt.v` in `Compiler.stmt/1`.
	assert af.chunk.code[2..3] == [u8(OpCode.pop)]
	// 0003
	assert af.chunk.code[3..4] == [u8(OpCode.return)]

	mut bv, mut bf, bc := asserts.compile_code('')!
	{
		bf.name = 'a' // TODO: FIXME: this is messy and a shoehorn...

		// bv.disassemble('${@FN} ==\n== ${bc.source}', bf.chunk)
		// dump(bf.chunk.code)

		assert bf.chunk.code.len == 1
		// 0001
		assert bf.chunk.code[0..1] == [u8(OpCode.return)]
	}

	assert af.chunk.constants.len == 1
	assert af.chunk.constants[0] as vm.Fn == bf

	asserts.call_and_run(mut av, af, ac)!

	assert av.stack_last_popped() as vm.Fn == bf
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}
