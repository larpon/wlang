import w
import w.bytecode as bc
import w.asserts
import w.vm

const m = &vm.Memory{}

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

// NOTE: these leave nothing on the stack since "outer" does not return anything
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
		small_program_0:           m.make_value(3)
		small_program_0_semicolon: m.make_value(3)
		small_program_1:           m.make_value(10)
		small_program_1_semicolon: m.make_value(10)
		small_program_2:           m.make_value(bc.c_nil) // void function call exprs leaves a nil on the stack (like all other exprs)
		small_program_2_semicolon: m.make_value(bc.c_nil) // void function call exprs leaves a nil on the stack (like all other exprs)
		small_program_3:           m.make_value(10)
		small_program_3_semicolon: m.make_value(10)
		small_program_4:           m.make_value(50)
		small_program_4_semicolon: m.make_value(50)
	}
	asserts.expect_last_popped_value(code_and_result)!
}
