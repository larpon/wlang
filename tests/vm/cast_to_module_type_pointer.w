$import './test_modules/heap_struct_mod' as mod

fn main() {
	b :: mod.new_box(7)
	raw :&void: b
	q :: &mod.Box(raw)
	assert q.v == 7
	assert q != nil
}
