import w.vm { OpCode, Value }
import w.asserts

// TODO: make sure the following are not allowed:
// `fn () { <body> }` <- this is an *unused* anonymous function, never assigned to a var, never called ...
// `fn () { a := 1 }()` <- this is techinaclly *valid* since it is called
// `fn a() { <body> }` <- this is *valid* since it has a name and should thus be registered by
// it's indent `a` for later use. The thing is we need to somehow create an `a :: fn(){ <body> }` behind the scenes to make it work universally??
// no_arg :: fn a() { <body> } <- this is invalid: `a` should not be it's ident, `no_arg` is it's ident.

fn test_last_popped_values_of_function_calls_with_no_arguments() {
	test_value_case_0_fn := asserts.compile_code_to_vm_function('', 'a')!
	test_value_case_1_fn := asserts.compile_code_to_vm_function('', 'no_return')!
	// test_value_case_2_fn := asserts.compile_code_to_vm_function('', 'no_return_two')!
	// test_value_case_3_fn := asserts.compile_code_to_vm_function('', 'a := 1')!
	test_value_case_4_fn := asserts.compile_code_to_vm_function('', '')!
	code_and_result := {
		'five_plus_ten :: fn() int { return 5 + 10 }; five_plus_ten()':                                                                  Value(15)
		'one :: fn() int { return 1 }; two :: fn() int { return 2 }; one() + two()':                                                     Value(3)
		'a :: fn() int { return 1 }; b :: fn() int { return a() + 1 }; c :: fn() int { return b() + 1 }; c();':                          Value(3)
		'one :: fn() int { return 5 }; two :: fn() int { return one() }; three :: fn() int { return two() }; three()':                   Value(5)
		'fn one() int { return 5 }; fn two() int { return one() }; fn three() int { return two() }; three()':                            Value(5)
		'fn a() {}':                                                                                                                     Value(test_value_case_0_fn)
		'returns_one :: fn() int { return 1 }; returns_one_returner :: fn() fn() int { return returns_one }; returns_one_returner()();': Value(1)
		// TODO: make this work (note the semicolon): 'returns_one :: fn() int { return 1; }; returns_one_returner :: fn() fn() int { return returns_one; }; returns_one_returner()();': Value(1)
		// TODO: 'early_exit :: fn() int { return 99; 100; }; early_exit();' <- this errors correctly but is not tested, ad a test.
		// TODO: 'early_exit :: fn() int { return 99; return 100; }; early_exit()': Value(99) // <- this errors incorrectly due to some type confusion
		'no_return :: fn() {}; no_return();':                                                                                            Value(test_value_case_1_fn)
		// 'no_return :: fn() {}; no_return_two :: fn() { no_return(); }; no_return(); no_return_two();':                                   Value(test_value_case_2_fn)
		// TODO: currently nil: 'fn (){ a := 1 }()': Value(test_value_case_3_fn)
		'fn (){}()':                                                                                                                     Value(test_value_case_4_fn) // TODO: this should... uhm.. probably fail? it's useless... I think?
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_calling_function_directly_after_short_declaration() {
	code := 'fn a() { return 24 }()'
	mut av, af, ac := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..3] == [u8(OpCode.call)]
	// 0004
	assert af.chunk.code[4..5] == [u8(OpCode.pop)]
	// 0005
	assert af.chunk.code[5..6] == [u8(OpCode.return)]

	bf := af.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== return 24', bf.chunk)
		// dump(bf.chunk.code)

		assert bf.chunk.code.len == 3

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == Value(24)
	}

	assert af.chunk.constants.len == 1
	assert af.chunk.constants[0] as vm.Fn == bf

	asserts.call_and_run(mut av, af, ac)!

	assert av.stack_last_popped() == Value(24)
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_calling_no_arg_function_after_declaration() {
	code := 'no_arg :: fn () { return 24 }; no_arg()'
	mut av, af, ac := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..4] == [u8(OpCode.set_global), 1]
	// 0004
	assert af.chunk.code[4..6] == [u8(OpCode.get_global), 1]
	// 0006
	assert af.chunk.code[6..7] == [u8(OpCode.call)]
	// 0008
	assert af.chunk.code[8..9] == [u8(OpCode.pop)]
	// 0009
	assert af.chunk.code[9..10] == [u8(OpCode.return)]

	bf := af.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== return 24', bf.chunk)
		// dump(bf.chunk.code)

		assert bf.chunk.code.len == 3

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == Value(24)
	}

	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] as vm.Fn == bf
	assert af.chunk.constants[1] == Value('no_arg')

	asserts.call_and_run(mut av, af, ac)!

	assert av.stack_last_popped() == Value(24)
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_calling_anonymous_function_directly_after_short_declaration() {
	code := 'fn () { return 24 }()'
	mut av, af, ac := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..3] == [u8(OpCode.call)]
	// 0004
	assert af.chunk.code[4..5] == [u8(OpCode.pop)]
	// 0005
	assert af.chunk.code[5..6] == [u8(OpCode.return)]

	bf := af.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== return 24', bf.chunk)
		// dump(bf.chunk.code)

		assert bf.chunk.code.len == 3

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == Value(24)
	}

	assert af.chunk.constants.len == 1
	assert af.chunk.constants[0] as vm.Fn == bf

	asserts.call_and_run(mut av, af, ac)!

	assert av.stack_last_popped() == Value(24)
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}
