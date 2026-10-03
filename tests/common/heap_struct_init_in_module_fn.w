$import './test_modules/heap_struct_mod' as mod

fn main() {
	b :: mod.new_box(7)
	assert b.v == 7
	println(b.v)
}
