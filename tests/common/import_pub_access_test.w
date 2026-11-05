$import './test_modules/accessmod' as accessmod

fn test_import_pub_access() {
	assert accessmod.answer() == 42
	b :: accessmod.make_box(7)
	assert b.v == 7
	println('vis ok')
}

fn test_pub_method_of_module_type() {
	b := accessmod.make_box(7)
	assert b.value() == 7
	value_fn :: accessmod.Box.value
	assert value_fn(&b) == 7
}

fn test_comptime_for_lists_pub_methods_of_module_type() {
	names := ''
	$for m in $typeof(accessmod.Box).methods {
		names = '${names} ${m.name}'@temp
	}
	assert names == ' value'
}
