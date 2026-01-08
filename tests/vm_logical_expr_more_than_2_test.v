import w.bytecode { Value }
import w.asserts

fn test_last_popped_values_of_logical_expressions() {
	code_and_result_last_pop := {
		'true && true && true':    Value(true)
		'true && true && false':   Value(false)
		'true && (false || true)': Value(true)
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!
}
