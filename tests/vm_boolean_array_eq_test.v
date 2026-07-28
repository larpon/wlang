import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_last_popped_values_of_boolean_expressions() {
	code_and_result := {
		'a1 :: []int{}; a2 :: []int{}; a1 == a2':     m.make_value(true)
		'a1 :: [1, 2, 3]; a2 :: [1, 2, 3]; a1 == a2': m.make_value(true)
		'a1 :: [3, 2, 1]; a2 :: [1, 2, 3]; a1 != a2': m.make_value(true)
		'a1 :: [1, 2, 3]; a2 :: [1, 2, 3]; a1 != a2': m.make_value(false)
		'a1 :: [3, 2, 1]; a2 :: [1, 2, 3]; a1 == a2': m.make_value(false)
		'[1, 2, 3] == [1, 2, 3]':                     m.make_value(true)
	}
	asserts.expect_last_popped_value(code_and_result)!
}
