$import './test_modules/codedirmod' as codedirmod

fn test_code_file_is_the_name_of_this_file() {
	assert @code.file == 'compile_time_const_code_file_abs_test.w'
}

fn test_code_file_abs_is_the_absolute_path_of_this_file() {
	assert @code.file_abs == '${@code.dir}/${@code.file}'@temp
}

fn test_code_file_in_a_module_is_the_name_of_the_module_file() {
	assert codedirmod.c_file == 'codedirmod.w'
}
