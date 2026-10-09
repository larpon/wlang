$import './test_modules/fieldconstmod' as fieldconstmod

fn two() int {
	return fieldconstmod.scaled(2)
}

c_two :: $run two()

fn test_comptime_run_module_const_named_like_field() {
	assert c_two == 2000
}
