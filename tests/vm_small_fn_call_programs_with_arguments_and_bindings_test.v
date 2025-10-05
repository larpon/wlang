import w.vm { Value }
import w.asserts

const small_program_0_semicolon = 'sum :: fn(a int, b int) int { c := a + b; return c; }; sum(1, 2);'
const small_program_0 = 'sum :: fn(a int, b int) int {
  c := a + b return c
}
sum(1, 2)'

const small_program_1_semicolon = 'sum :: fn(a int, b int) int { c := a + b; return c; }; sum(1, 2) + sum(3, 4);'
const small_program_1 = 'sum :: fn(a int, b int) int {
  c := a + b
  return c
}
sum(1, 2) + sum(3, 4)'

const small_program_2_semicolon = 'sum :: fn(a int, b int) int { c := a + b; return c; }; outer :: fn() { sum(1, 2) + sum(3, 4); }; outer();'
const small_program_2 = 'sum :: fn(a int, b int) int {
  c := a + b
  return c
}
outer :: fn() {
  sum(1, 2) + sum(3, 4)
}
outer()'

const small_program_3_semicolon = 'sum :: fn(a int, b int) int { c := a + b; return c; }; outer :: fn() int { return sum(1, 2) + sum(3, 4); }; outer();'
const small_program_3 = 'sum :: fn(a int, b int) int {
  c := a + b
  return c
}
outer :: fn() int {
  return sum(1, 2) + sum(3, 4)
}
outer()'

const small_program_4_semicolon = 'global_num := 10; sum :: fn(a int, b int) int { c := a + b; return c + global_num; }; outer :: fn() int { return sum(1, 2) + sum(3, 4) + global_num; }; outer() + global_num;'
const small_program_4 = 'global_num := 10
sum :: fn(a int, b int) int {
  c := a + b
  return c + global_num
}
outer :: fn() int {
  return sum(1, 2) + sum(3, 4) + global_num
}
outer() + global_num'

fn test_last_popped_values_of_function_declarations() {
	code_and_result := {
		small_program_0:           Value(3)
		small_program_0_semicolon: Value(3)
		small_program_1:           Value(10)
		small_program_1_semicolon: Value(10)
		small_program_2:           Value(vm.c_nil) // TODO: nil since outer does not return anything.. this should be checked/reported
		small_program_2_semicolon: Value(vm.c_nil) // TODO: nil since outer does not return anything.. this should be checked/reported
		small_program_3:           Value(10)
		small_program_3_semicolon: Value(10)
		small_program_4:           Value(50)
		small_program_4_semicolon: Value(50)
	}
	asserts.expect_last_popped_value(code_and_result)!
}
