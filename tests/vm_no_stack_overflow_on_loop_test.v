import w.asserts
import w.bytecode { Value }

fn test_no_stack_overflow_on_loop() {
	code_and_result := {
		'n := 0; for i := 0; i < 10000; i++ { if i > 0 { n = n + 1 } }; n':  Value(9999)
		'n := 0; for i := 0; i < 100000; i++ { if i > 0 { n = n + 1 } }; n': Value(99999)
	}
	asserts.expect_last_popped_value(code_and_result)!
}
