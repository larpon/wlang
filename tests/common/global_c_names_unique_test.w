$import time
$import './test_modules/glob_a' as glob_a
$import './test_modules/glob_a_b' as glob_a_b

global_time_second :: 5 // deliberate global variable name

fn read_program_global() int {
	return global_time_second
}

fn test_global_c_names_unique() {
	assert glob_a.b_c == 1
	assert glob_a_b.c == 2
	assert glob_a.get() == 1
	assert glob_a_b.get() == 2
	assert read_program_global() == 5
	assert i64(time.second) == 1000000000
}
