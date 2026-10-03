$import './test_modules/heap_struct_mod' as mod

fn test_heap_struct_init_in_module_fn() {
	b :: mod.new_box(7)
	assert b.v == 7
	println(b.v)
}
