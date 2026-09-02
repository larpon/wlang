import w.bytecode
import w.vm
import w.asserts

const m = &vm.Memory{}

fn test_last_popped_values_of_string_identifier_literal_expressions() {
	code_and_result_last_pop := {
		'"monkey"':                     'monkey'
		'm := "mon"; "\${m}key"':       'monkey'
		'm := "mon"; "\${m}keybanana"': 'monkeybanana'
	}
	asserts.expect_last_popped_string(code_and_result_last_pop)!
}

fn test_chunk_state_of_string_literal_expressions() {
	code := '"monkey"'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert asserts.op_names(acl.fun.chunk, offset) == ['constant', 'pop', 'return']

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert av.format_value(acl.fun.chunk.constants[const_offset + 0]) == 'monkey'
	asserts.call_and_run(mut av, acl, facts)!

	assert av.format_value(av.stack_last_popped()) == 'monkey'
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_string_concat_is_a_checker_error() {
	asserts.expect_errors({
		'"mon" + "key"':         asserts.ErrorMatch{
			error:   '<memory>:1:7: error: string concatenation with `+` is not allowed. Use string interpolation instead via `"\${x}\${y}"`\n"mon" + "key"\n      ~'
			pass_at: 95.0
		}
		'a := "mon"; a + "key"': asserts.ErrorMatch{
			error:   '<memory>:1:15: error: string concatenation with `+` is not allowed. Use string interpolation instead via `"\${x}\${y}"`\na := "mon"; a + "key"\n              ~'
			pass_at: 95.0
		}
	})!
}

fn test_string_concat_with_a_non_string_is_a_checker_error() {
	asserts.expect_errors({
		'"mon" + 1':            asserts.ErrorMatch{
			error:   '<memory>:1:7: error: string concatenation with `+` is not allowed. Use string interpolation instead via `"\${x}\${y}"`\n"mon" + 1\n      ~'
			pass_at: 95.0
		}
		'1 + "mon"':            asserts.ErrorMatch{
			error:   '<memory>:1:3: error: string concatenation with `+` is not allowed. Use string interpolation instead via `"\${x}\${y}"`\n1 + "mon"\n  ~'
			pass_at: 95.0
		}
		'a := "mon"; a + 42.0': asserts.ErrorMatch{
			error:   '<memory>:1:15: error: string concatenation with `+` is not allowed. Use string interpolation instead via `"\${x}\${y}"`\na := "mon"; a + 42.0\n              ~'
			pass_at: 95.0
		}
		'a := "mon"; a + true': asserts.ErrorMatch{
			error:   '<memory>:1:15: error: string concatenation with `+` is not allowed. Use string interpolation instead via `"\${x}\${y}"`\na := "mon"; a + true\n              ~'
			pass_at: 95.0
		}
	})!
}
