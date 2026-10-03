$import './test_modules/shadowouter' as shadowouter

fn test_method_call_on_local_named_like_module() {
	// `shadowouter` is also local inside `shadowvarmod.run` that `shadowouter` imports...
	// TODO: this is confusing behavior... think of solutions...
	assert shadowouter.run_inner() == 7
}
