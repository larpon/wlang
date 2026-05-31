import w.bytecode
import w.asserts
import w.vm

const m = &vm.Memory{}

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
  } else {
    return fibonacci(x - 1) + fibonacci(x - 2)
  }
}
fibonacci(15)'

const program_04 = '
fibonacci :: fn(x int) int {
  if x == 0 {
    return 0
  } else if (x == 1) {
    return 1
  }
  return fibonacci(x - 1) + fibonacci(x - 2)
}
fibonacci(15)'

const program_05 = '
fun :: fn(x int) int {
  if x <= 0 {
    return 0
  }
  return fun(x - 1) + fun(x - 2)
}
fun(15)'

const program_06 = 'fn fib(n int) int {
  if n < 2 { return n }
  return fib(n - 2) + fib(n - 1)
}
println(fib(27))'

const program_07 = 'fn fib(n int) int {
  if n < 2 {
    if n == 0 {
      return 0
    } else if (n == 1) {
      return 1
    }
    return n
  }
  return fib(n - 2) + fib(n - 1)
}
println(fib(27))'

const program_08 = 'fn fib(n int) int {
  if n < 2 { return n }
  return fib(n - 2) + fib(n - 1)
}
println(fib(35))'

fn test_last_popped_values_of_small_programs() {
	code_and_result := {
		program_01: m.make_value(610)
		program_02: m.make_value(610)
		program_03: m.make_value(610)
		program_04: m.make_value(610)
		program_05: m.make_value(0)
		program_06: m.make_value(196418)
		program_07: m.make_value(196418)
		// program_08: m.make_value(9227465) // TODO: runs correctly but is very slow (~27s) compared to e.g. V (C)
	}
	asserts.expect_last_popped_value(code_and_result)!
}
