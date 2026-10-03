$import mem
$import './test_modules/testrelmod' as relmod

struct Allocator {
	tag int
}

fn main() {
	m :: mem.Allocator{on_alloc: nil, user_data: nil}
	t :: relmod.Allocator{tag: 7}
	l :: Allocator{tag: 900}
	assert m.on_alloc == nil
	assert m.user_data == nil
	assert t.tag == 7
	assert l.tag == 900
	println(m)
	println(t)
	println(l)
}
