$import './test_modules/globalinitcall' as gic

fn test_module_global_init_calls_fn() {
	println(gic.answer)
	println(gic.greeting)
}
