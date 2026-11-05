$import os

c_modules :: @w.modules

fn test_w_modules_is_the_absolute_dir_of_the_stdlib_modules() {
	a := context.temp_allocator
	assert os.is_abs_path(c_modules)
	assert os.is_file(os.join_path(c_modules, 'builtin', 'builtin.w', a), a)

	builtin_source :: os.read_file(os.join_path(c_modules, 'builtin', 'builtin.w', a), a) or { panic(err.msg()) }
	checkout_source :: os.read_file(os.join_path(@code.dir, '..', '..', 'modules', 'builtin', 'builtin.w', a), a) or {
		panic(err.msg())
	}
	assert builtin_source == checkout_source
}
