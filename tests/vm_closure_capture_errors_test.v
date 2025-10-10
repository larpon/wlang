import w.vm
import w.asserts { ErrorMatch }

const small_program_07 = '// GOAL 2
a :: 1
b :: 2
// Capturing a and b is unnecessary
first_local :: fn[a,b]() fn()int {
  c :: 3
  d :: 4
  v :: a + b + c + d
  second_local :: fn[c,d]() int {
    e :: 5
    f :: 6
    return a + b + c + d + e + f
  }
  return second_local
}
first_local()()'

fn test_last_error_of_closure() {
	code_and_result := {
		small_program_07: ErrorMatch{
			error:   '(expects.v:123) compile_code VM compile failed: <memory>:0:0: error: (compiler_expr.v:123) no need to capture variable "a" from global scope
<memory>:0:0: error: (compiler_expr.v:123) no need to capture variable "b" from global scope'
			pass_at: 94
		}
	}
	asserts.expect_errors(code_and_result)!
}
