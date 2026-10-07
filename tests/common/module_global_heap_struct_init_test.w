$import './test_modules/heapglobalmod' as heapglobalmod

fn test_module_global_heap_struct_init() {
	assert heapglobalmod.get() == 7
}
