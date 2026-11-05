// test `$run` code using types declared *after* the `$run` itself
fn test_types_declared_after_use() {
	assert alias_local == 2
	assert enum_short == 1
	assert array_len == 2
	assert fixed_array_len == 2
	assert nested_field == 2
}

alias_local :: $run make_alias_local()
enum_short :: $run make_enum_short()
array_len :: $run make_array()
fixed_array_len :: $run make_fixed_array()
nested_field :: $run make_nested_field()

fn make_alias_local() int {
	m :Moons: 2
	return m
}

fn make_enum_short() int {
	c :Color: .green
	return int(c)
}

fn make_array() int {
	a := []Elem{len: 2}
	n :: a.len
	a.free()
	return n
}

fn make_fixed_array() int {
	a :: [2]Elem{}
	return a.len
}

fn make_nested_field() int {
	o := Outer{}
	o.inner.v = 2
	return o.inner.v
}

alias Moons = int

enum Color {
	red
	green
}

struct Elem {
	v int
}

struct Outer {
	inner Inner
}

struct Inner {
	v int
}
