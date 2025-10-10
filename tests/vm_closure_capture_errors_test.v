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

// TODO: this should error that "c" is not in scope / unresolveable. Currently this results in a cryptic "V panic: could not get free value at index 0"
const small_program_08 = '
new_adder :: fn(a int, b int) fn(int)int {
  c :: a + b
  return fn(d int) { return c + d }
}
adder :: new_adder(1, 2)
adder(8)'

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
