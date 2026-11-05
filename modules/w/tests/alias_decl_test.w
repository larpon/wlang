alias UInt32 = u32

alias IntFn = fn (int) int

struct IntFnContainer {
	cb IntFn
}

fn (x UInt32) doubled() u32 {
	return x + x
}

fn add1(x int) int {
	return x + 1
}

fn test_alias_value_is_primitive() {
	x :UInt32= 5
	assert x + 3 == u32(8)
	r :rune= 65
	assert r == u32(65)
}

fn test_alias_method_call() {
	v :UInt32= 5
	assert v.doubled() == u32(10)
}

fn test_alias_fn_type() {
	cb :IntFn: add1
	assert cb(4) == 5
	cb_nil :IntFn: nil
	assert cb_nil == nil
	s := IntFnContainer{
		cb: add1
	}
	assert s.cb(4) == 5
	empty :: IntFnContainer{}
	assert empty.cb == nil
}
