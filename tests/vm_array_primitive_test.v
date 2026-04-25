import w.asserts

fn test_empty_array_init_script() {
	asserts.interpret_code('a := []int{}
assert a.len == 0
assert a.cap == 0')!
}

fn test_empty_array_init_main() {
	asserts.interpret_code('fn main() {
  a := []int{}
  assert a.len == 0
  assert a.cap == 0
}')!
}

fn test_empty_f64_array_script() {
	asserts.interpret_code('a := []f64{}
assert a.len == 0')!
}

fn test_empty_f64_array_main() {
	asserts.interpret_code('fn main() {
  a := []f64{}
  assert a.len == 0
}')!
}

fn test_1_element_f64_array_script() {
	asserts.interpret_code('a := []f64{}
a << 1.0
assert a.len == 1')!
}

fn test_1_element_f64_array_main() {
	asserts.interpret_code('fn main() {
  a := []f64{}
  a << 1.0
  assert a.len == 1
}')!
}
