import w.vm { Value }
import w.asserts

const program_01 = '
fibonacci :: fn(x int) int {
  if x == 0 {
    return 0
  } else {
    if (x == 1) {
      return 1
    } else {
      return fibonacci(x - 1) + fibonacci(x - 2)
    }
  }
}
fibonacci(15)'

const program_02 = '
fibonacci :: fn(x int) int {
  if x == 0 {
    return 0
  } else if (x == 1) {
    return 1
  } else {
    return fibonacci(x - 1) + fibonacci(x - 2)
  }
}
fibonacci(15)'

const program_03 = '
fibonacci :: fn(x int) int {
  if x == 0 {
    return 0
  } else if (x == 1) {
    return 1
  }
  return fibonacci(x - 1) + fibonacci(x - 2)
}
fibonacci(15)'

const tmp_program_03 = '
fibonacci :: fn(x int) int {
  if x == 0 {
    return 0
  } else if (x == 1) {
    return 1
  } else {
    return fibonacci(x - 1) + fibonacci(x - 2)
  }
}
fibonacci(15)'

fn test_last_popped_values_of_small_programs() {
	code_and_result := {
		program_01:     Value(610)
		program_02:     Value(610)
		// TODO: this is a nightmare: program_03: Value(610)
		tmp_program_03: Value(610)
	}
	asserts.expect_last_popped_value(code_and_result)!
}
