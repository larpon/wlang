$import './test_modules/globalstructarr' as globalstructarr

fn test_module_global_struct_with_array_field() {
	assert globalstructarr.three.items.len == 2
	assert globalstructarr.three.items[0] == 3
	assert globalstructarr.three.items[1] == 4
	assert globalstructarr.three.tag == 1
}
