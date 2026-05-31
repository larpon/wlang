import w.asserts
import w.bytecode
import w.vm

const m = &vm.Memory{}

fn test_alias_value_is_primitive() {
	code_and_result := {
		'alias UInt32 = u32; x :UInt32= 5; x + 3': m.make_value(u32(8))
		// Test `rune` alias from builtin.w
		'r :rune= 65; r':                          m.make_value(u32(65))
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_alias_method_dispatch() {
	code_and_result := {
		'alias UInt32 = u32; fn (x UInt32) doubled() u32 { return x + x }; v :UInt32= 5; v.doubled()': m.make_value(u32(10))
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_alias_fn_type() {
	code_and_result := {
		'alias Fn = fn(int) int; fn add1(x int) int { return x + 1 }; cb :Fn:add1; cb(4)':                              m.make_value(int(5))
		'alias Fn = fn(int) int; cb :Fn:nil; 1':                                                                        m.make_value(int(1))
		'alias Fn = fn(int) int; fn add1(x int) int { return x + 1 }; struct St { cb Fn }; s := St{cb: add1}; s.cb(4)': m.make_value(int(5))
		'alias Fn = fn(int) int; struct St { cb Fn }; s := St{}; 1':                                                    m.make_value(int(1))
	}
	asserts.expect_last_popped_value(code_and_result)!
}
