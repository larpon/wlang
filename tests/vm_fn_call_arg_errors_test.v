import w.asserts { ErrorMatch }
import w.vm

const m = &vm.Memory{}

// TODO: make sure the following are fixed/attended:
// `fn () { <body> }` <- this is an *unused* anonymous function, never assigned to a var, never called ...
// no_arg :: fn a() { <body> } <- this is invalid: `a` should not be it's ident, `no_arg` is it's ident.
// 'early_exit :: fn() int { return 99; return 100; }; early_exit()': m.make_value(99) // <- this errors incorrectly due to some type confusion, it is invald to return twice

fn test_last_error_of_function_with_mixed_arguments() {
	code_and_result := {
		'fn() { 1 }(1)':                 ErrorMatch{
			error:   '<memory>:0:0: error: (vm.v:123) error calling function: (vm.v:123) call expected 0 arguments but got 1 calling "anon_1"'
			pass_at: 93
		}
		'fn(a int) { a }()':             ErrorMatch{
			error:   '<memory>:0:0: error: (vm.v:123) error calling function: (vm.v:123) call expected 1 arguments but got 0 calling "anon_1"'
			pass_at: 93
		}
		'fn(a int, b int) { a + b }(1)': ErrorMatch{
			error:   '<memory>:0:0: error: (vm.v:123) error calling function: (vm.v:123) call expected 2 arguments but got 1 calling "anon_1"'
			pass_at: 93
		}
		// TODO: disabled for now, all this is a mess. Connection with "small_rescursive_program_01" in `tests/vm_recursive_closure_fn_test.v`...
		// 		'early_exit :: fn() int { return 99; 100; }; early_exit();': ErrorMatch{
		// 			error:   '<memory>:1:37: error: (expr.v:516) function should return "int"
		// early_exit :: fn() int { return 99; 100; }; early_exit();
		//                                     ~~~"'
		// 			pass_at: 94
		// 		}
	}
	asserts.expect_errors(code_and_result)!
}
