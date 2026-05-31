import w.bytecode
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_last_popped_values_of_logical_expressions() {
	code_and_result_last_pop := {
		'true && true && true':    m.make_value(true)
		'true && true && false':   m.make_value(false)
		'true && (false || true)': m.make_value(true)
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!
}
