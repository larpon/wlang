$import './test_modules/fieldconstmod' as fieldconstmod

$load './loaded_local_named_like_module.w'

fn test_method_call_on_loaded_local_named_like_module() {
	// `fieldconstmod` is local in the `$load`ed file
	// TODO: this is confusing behavior... think of solutions...
	assert grab_second() == 102
	_ = fieldconstmod.scaled(1)
}
