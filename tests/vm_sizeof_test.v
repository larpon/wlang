import w
import w.code
import w.asserts
import w.bytecode { Value }

fn test_sizeof_primitive_values() {
	code_and_result := {
		'\$sizeof(int)':     Value(int(sizeof(int)))
		'\$sizeof(u8)':      Value(int(sizeof(u8)))
		'\$sizeof(u16)':     Value(int(sizeof(u16)))
		'\$sizeof(u32)':     Value(int(sizeof(u32)))
		'\$sizeof(u64)':     Value(int(sizeof(u64)))
		'\$sizeof(i8)':      Value(int(sizeof(i8)))
		'\$sizeof(i16)':     Value(int(sizeof(i16)))
		'\$sizeof(i32)':     Value(int(sizeof(i32)))
		'\$sizeof(i64)':     Value(int(sizeof(i64)))
		'\$sizeof(f32)':     Value(int(sizeof(f32)))
		'\$sizeof(f64)':     Value(int(sizeof(f64)))
		'\$sizeof(bool)':    Value(int(sizeof(bool)))
		'\$sizeof(voidptr)': Value(int(sizeof(voidptr)))
		'\$sizeof(usize)':   Value(int(sizeof(usize)))
		'\$sizeof(isize)':   Value(int(sizeof(isize)))
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_sizeof_in_expressions() {
	code_and_result := {
		'\$sizeof(int) + \$sizeof(u8)': Value(int(sizeof(int)) + int(sizeof(u8)))
		'\$sizeof(f64) * 2':            Value(int(sizeof(f64)) * 2)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_sizeof_in_assert_script() {
	res, _, _ := code.interpret(code.Config{
		input: w.Input{
			source: 'assert \$sizeof(int) == ${sizeof(int)}'
			type:   .code
		}
	})!
	assert res == .ok
}

fn test_sizeof_in_assert_main() {
	res, _, _ := code.interpret(code.Config{
		input: w.Input{
			source: 'fn main() {
  assert \$sizeof(int) == ${sizeof(int)}
}'
			type:   .code
		}
	})!
	assert res == .ok
}

fn test_sizeof_in_declaration_script() {
	res, _, _ := code.interpret(code.Config{
		input: w.Input{
			source: 'sz := \$sizeof(f64)
assert sz == ${sizeof(f64)}'
			type:   .code
		}
	})!
	assert res == .ok
}

fn test_sizeof_in_declaration_main() {
	res, _, _ := code.interpret(code.Config{
		input: w.Input{
			source: 'fn main() {
  sz := \$sizeof(f64)
  assert sz == ${sizeof(f64)}
}'
			type:   .code
		}
	})!
	assert res == .ok
}
