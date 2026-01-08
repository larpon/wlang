import w.bytecode { Value }
import w.asserts

fn test_last_popped_values_of_logical_expressions() {
	code_and_result_last_pop := {
		'1 < 2 && 100 + 1 == 101 && true':           Value(true)
		'1 < 2 && 100 + 1 == 100 || 100 + 1 == 101': Value(true)
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!
}
