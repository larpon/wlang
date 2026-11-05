$import './test_modules/polycmpmod' as polycmpmod

enum Color {
	red
}

fn test_array_str_of_same_named_enum_in_other_module() {
	local :: [Color.red]
	other :: [polycmpmod.Color.blue, .green]
	assert '${local}' == '[.red]'
	assert '${other}' == '[.blue, .green]'
}
