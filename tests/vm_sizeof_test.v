import w.asserts
import w.bytecode
import w.vm

const m = &vm.Memory{}

fn test_sizeof_primitive_values() {
	code_and_result := {
		'\$sizeof(int)':   m.make_value(int(sizeof(int)))
		'\$sizeof(u8)':    m.make_value(int(sizeof(u8)))
		'\$sizeof(u16)':   m.make_value(int(sizeof(u16)))
		'\$sizeof(u32)':   m.make_value(int(sizeof(u32)))
		'\$sizeof(u64)':   m.make_value(int(sizeof(u64)))
		'\$sizeof(i8)':    m.make_value(int(sizeof(i8)))
		'\$sizeof(i16)':   m.make_value(int(sizeof(i16)))
		'\$sizeof(i32)':   m.make_value(int(sizeof(i32)))
		'\$sizeof(i64)':   m.make_value(int(sizeof(i64)))
		'\$sizeof(f32)':   m.make_value(int(sizeof(f32)))
		'\$sizeof(f64)':   m.make_value(int(sizeof(f64)))
		'\$sizeof(bool)':  m.make_value(int(sizeof(bool)))
		// TODO: '\$sizeof(&void)': m.make_value(int(sizeof(voidptr)))
		'\$sizeof(usize)': m.make_value(int(sizeof(usize)))
		'\$sizeof(isize)': m.make_value(int(sizeof(isize)))
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_sizeof_in_expressions() {
	code_and_result := {
		'\$sizeof(int) + \$sizeof(u8)': m.make_value(int(sizeof(int)) + int(sizeof(u8)))
		'\$sizeof(f64) * 2':            m.make_value(int(sizeof(f64)) * 2)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_sizeof_in_assert_script() {
	asserts.interpret_code('assert \$sizeof(int) == ${sizeof(int)}')!
}

fn test_sizeof_in_assert_main() {
	asserts.interpret_code('fn main() {
  assert \$sizeof(int) == ${sizeof(int)}
}')!
}

fn test_sizeof_in_declaration_script() {
	asserts.interpret_code('sz := \$sizeof(f64)
assert sz == ${sizeof(f64)}')!
}

fn test_sizeof_in_declaration_main() {
	asserts.interpret_code('fn main() {
  sz := \$sizeof(f64)
  assert sz == ${sizeof(f64)}
}')!
}
