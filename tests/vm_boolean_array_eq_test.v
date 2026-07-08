// import w.asserts
// import w.bytecode
import w.vm

const m = &vm.Memory{}

fn test_last_popped_values_of_boolean_expressions() {
	// TODO:figure out how pointer comparison should work in W.
	// code_and_result := {
	// 	// TODO: array equality should compare elements, not data pointers - currently returns false for separately allocated empty arrays
	// 	'a1 :: []int{}; a2 :: []int{}; a1 == a2':     m.make_value(true)
	// 	'a1 :: [1, 2, 3]; a2 :: [1, 2, 3]; a1 == a2': m.make_value(true)
	// 	'a1 :: [3, 2, 1]; a2 :: [1, 2, 3]; a1 != a2': m.make_value(true)
	// 	'a1 :: [1, 2, 3]; a2 :: [1, 2, 3]; a1 != a2': m.make_value(false)
	// 	'a1 :: [3, 2, 1]; a2 :: [1, 2, 3]; a1 == a2': m.make_value(false)
	// 	'a1 :: [1]; a2 :: ["1"]; a1 == a2':           m.make_value(false) // TODO: should be a CAT check error, types does not match
	// 	'[1, 2, 3] == [1, 2, 3]':                     m.make_value(true)
	// }
	// asserts.expect_last_popped_value(code_and_result)!
}
