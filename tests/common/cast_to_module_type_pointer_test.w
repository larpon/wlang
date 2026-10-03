$import './test_modules/heap_struct_mod' as mod

fn test_cast_to_module_type_pointer() {
	b :: mod.new_box(7)
	raw :&void: b
	q :: &mod.Box(raw)
	assert q.v == 7
	assert q != nil
}
