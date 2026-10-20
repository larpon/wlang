$import os
$import './test_modules/codedirmod' as codedirmod

c_dir :: @code.dir

fn test_code_dir_is_the_absolute_dir_of_this_file() {
	assert os.is_abs_path(c_dir)
	assert c_dir.ends_with('tests/common')
	assert c_dir == @code.root
}

fn test_code_dir_in_a_module_is_the_dir_of_the_module_file() {
	assert codedirmod.c_dir == '${c_dir}/test_modules/codedirmod'@temp
}

fn test_w_modules_in_a_module_is_the_same() {
	assert codedirmod.c_modules == @w.modules
}
