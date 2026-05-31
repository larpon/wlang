import w.bytecode
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_last_popped_values_of_logical_expressions() {
	code_and_result_last_pop := {
		'1 < 2 && 100 + 1 == 101 && true':           m.make_value(true)
		'1 < 2 && 100 + 1 == 100 || 100 + 1 == 101': m.make_value(true)
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!
}
