$import mem

struct Inner {
	v int
}

fn (i Inner) tag() int {
	return 1
}

alias MyAlias = Inner

@[shadow]
fn (a MyAlias) tag() int {
	return 2
}

alias MyU = u32

@[shadow]
pub fn (m MyU) str(a mem.Allocator) string {
	return 'MyU(${u32(m)})'@(a)
}

fn test_alias_method_shadow_attr() {
	a := MyAlias{v: 0}
	i := Inner{v: 0}
	assert a.tag() == 2
	assert i.tag() == 1
	m := MyU(7)
	assert m.str() == 'MyU(7)'
	assert '${m}' == 'MyU(7)'
	assert '${MyU(9)}' == 'MyU(9)'
	println('ok')
}
