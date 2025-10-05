import w.vm
import w.asserts { ErrorMatch }

// TODO: make sure the following are fixed/attended:

fn test_last_error_of_function_with_mixed_arguments() {
	code_and_result := {
		'fn() { 1 }(1)':                 ErrorMatch{
			error:   '<memory>:0:0: error: (vm.v:123) error calling function: (vm.v:123) call expected 0 arguments but got 1'
			pass_at: 95
		}
		'fn(a int) { a }()':             ErrorMatch{
			error:   '<memory>:0:0: error: (vm.v:123) error calling function: (vm.v:123) call expected 1 arguments but got 0'
			pass_at: 95
		}
		'fn(a int, b int) { a + b }(1)': ErrorMatch{
			error:   '<memory>:0:0: error: (vm.v:123) error calling function: (vm.v:123) call expected 2 arguments but got 1'
			pass_at: 95
		}
	}
	asserts.expect_errors(code_and_result)!
}
