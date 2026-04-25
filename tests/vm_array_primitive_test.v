import w
import w.code

fn test_empty_array_init_script() {
	res, _, _ := code.interpret(code.Config{
		input: w.Input{
			source: 'a := []int{}
assert a.len == 0
assert a.cap == 0'
			type:   .code
		}
	})!
	assert res == .ok
}

fn test_empty_array_init_main() {
	res, _, _ := code.interpret(code.Config{
		input: w.Input{
			source: 'fn main() {
  a := []int{}
  assert a.len == 0
  assert a.cap == 0
}'
			type:   .code
		}
	})!
	assert res == .ok
}

fn test_empty_f64_array_script() {
	res, _, _ := code.interpret(code.Config{
		input: w.Input{
			source: 'a := []f64{}
assert a.len == 0'
			type:   .code
		}
	})!
	assert res == .ok
}

fn test_empty_f64_array_main() {
	res, _, _ := code.interpret(code.Config{
		input: w.Input{
			source: 'fn main() {
  a := []f64{}
  assert a.len == 0
}'
			type:   .code
		}
	})!
	assert res == .ok
}

fn test_1_element_f64_array_script() {
	res, _, _ := code.interpret(code.Config{
		input: w.Input{
			source: 'a := []f64{}
  a << 1.0
  assert a.len == 1'
			type:   .code
		}
	})!
	assert res == .ok
}

fn test_1_element_f64_array_main() {
	res, _, _ := code.interpret(code.Config{
		input: w.Input{
			source: 'fn main() {
  a := []f64{}
  a << 1.0
  assert a.len == 1
}'
			type:   .code
		}
	})!
	assert res == .ok
}
