$import './test_modules/modglobalreadmod' as modglobalreadmod

fn test_module_const_array_read_from_program() {
	assert modglobalreadmod.names.len == 2
	assert modglobalreadmod.names[1] == 'c'
	n := 0
	for i, name in modglobalreadmod.names {
		assert name == modglobalreadmod.names[i]
		n++
	}
	assert n == 2
}

fn test_module_global_read_after_module_change() {
	modglobalreadmod.bump()
	assert modglobalreadmod.counter == 1
	assert modglobalreadmod.arr.len == 1
}
