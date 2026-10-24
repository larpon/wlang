$import './test_modules/implicitstrmod' as implicitstrmod

// NOTE: `$run` rewrites modules *before* implicit `str()` methods are generated...
run_value :: $run run_value_fn()

fn run_value_fn() string {
	return 'run'
}

fn test_implicit_str_call_in_module_with_comptime_run() {
	assert run_value == 'run'
	assert implicitstrmod.name(.sub) == 'op: sub'
}
