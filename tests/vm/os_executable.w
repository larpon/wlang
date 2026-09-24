$import mem
$import os

fn test_is_abs_path() {
	assert !os.is_abs_path('')
	assert !os.is_abs_path('a')
	assert !os.is_abs_path('./a/b')
	$if @os.windows {
		assert os.is_abs_path('C:\\a')
		assert os.is_abs_path('\\\\server\\share')
		assert !os.is_abs_path('C:a')
	} $else {
		assert os.is_abs_path('/')
		assert os.is_abs_path('/a/b')
	}
}

fn test_wd_at_startup(a mem.Allocator) {
	wd :: os.getwd(a)
	assert wd != ''
	assert os.is_abs_path(wd)
	assert os.wd_at_startup == wd
	a.free(wd.str)
}

fn test_executable(a mem.Allocator) {
	exe :: os.executable(a)
	assert os.is_abs_path(exe)
	assert os.is_file(exe, a)
	a.free(exe.str)
}

fn main() {
	a :: mem.default_allocator()
	test_is_abs_path()
	test_wd_at_startup(a)
	test_executable(a)
	println('ok')
}
