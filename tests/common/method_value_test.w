struct Foo {
	n int
}

fn (f &Foo) plus_one() int {
	return f.n + 1
}

fn (f &Foo) plus_two() int {
	return f.n + 2
}

fn (f &Foo) name() string {
	return 'foo'
}

union Bits {
	i u32
	f f32
}

fn (b &Bits) low_byte() u32 {
	return b.i & 0xff
}

alias FooFn = fn (f &Foo) int

fn apply(f FooFn, foo &Foo) int {
	return f(foo)
}

fn test_method_value_call_result() {
	foo := Foo{n: 40}
	g :: Foo.plus_two
	assert g(&foo) == 42
	h :: Foo.name
	assert h(&foo) == 'foo'
	lb :: Bits.low_byte
	bits := Bits{i: 0x1234}
	assert lb(&bits) == 0x34
}

fn test_method_value_stored() {
	foo := Foo{n: 40}
	fns := []FooFn{}
	fns << Foo.plus_one
	fns << Foo.plus_two
	assert fns.len == 2
	assert fns[0](&foo) == 41
	assert fns[1](&foo) == 42
	assert apply(Foo.plus_two, &foo) == 42
	fns.free()
}
