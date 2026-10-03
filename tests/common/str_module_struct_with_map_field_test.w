$import './test_modules/strmapmod' as strmapmod

fn test_str_module_struct_with_map_field() {
	t := strmapmod.make()
	s := t.str()
	assert s == "Table {\n  name: 'a'\n  pos: #{'x': 1}\n}"
	println(s)
}
