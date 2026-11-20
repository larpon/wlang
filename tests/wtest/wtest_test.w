$test {
	compare: false // temporary folder names
}

$import mem
$import os
$import w.test.build

fn w_dir(a mem.Allocator) string {
	return tmp_dir('wtest_w', a)
}

fn testsuite_begin() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_wtest', allocator: a) or { panic(err.msg()) }
	dir := w_dir(a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	os.cp(w_bin, os.join_path(dir, 'wlang', a), allocator: a) or { panic(err.msg()) }
	wtest_src := os.join_path(os.dir(@w.modules, a), 'cmd', 'wtest.w', a)
	os.cp(wtest_src, os.join_path(dir, 'wtest.w', a), allocator: a) or { panic(err.msg()) }
}

fn testsuite_end() {
	os.rmdir_all(w_dir(context.temp_allocator), context.temp_allocator) or {}
}

fn wlang_bin(a mem.Allocator) string {
	return os.join_path(w_dir(a), 'wlang', a)
}

// run_w runs `w_bin` with `args` without `W_EXE` set, which allows the tests to use their own `wlang`.
fn run_w(w_bin string, args string, a mem.Allocator) os.Result {
	w_exe := os.getenv('W_EXE', a) or { '' }
	os.unsetenv('W_EXE')
	defer {
		if w_exe != '' {
			os.setenv('W_EXE', w_exe, true)
		}
	}
	return os.execute('${os.quoted_path(w_bin, a)} ${args}'@(a), a)
}

fn tmp_dir(name string, a mem.Allocator) string {
	return os.join_path(os.w_tmp_dir(a), '${name}_${os.getpid()}'@(a), a)
}

fn test_wlang_test_reports_failures() {
	a := context.temp_allocator
	w_bin := wlang_bin(a)
	tmp := tmp_dir('wtest_failing', a)
	os.mkdir_all(tmp, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(tmp, a) or {}
	}
	file := os.join_path(tmp, 'failing_test.w', a)
	os.write_file(file, "fn test_ok() {\n\tassert 1 == 1\n}\n\nfn test_fail() {\n\tx := 2\n\tassert x == 3, 'msg'\n}\n", a) or {
		panic(err.msg())
	}
	res := run_w(w_bin, 'test ${os.quoted_path(file, a)}'@(a), a)
	assert res.exit_code == 1
	assert res.output.contains('${file}:7: ✗ fn test_fail'@(a))
	assert res.output.contains('> assert x == 3')
	assert res.output.contains('Left value: 2')
	assert res.output.contains('Right value: 3')
	assert res.output.contains('Message: msg')
	assert res.output.contains('1 failed, 0 passed, 0 skipped, 1 total')
}

fn test_wlang_test_reports_propagation_failures() {
	a := context.temp_allocator
	w_bin := wlang_bin(a)
	tmp := tmp_dir('wtest_propagation', a)
	os.mkdir_all(tmp, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(tmp, a) or {}
	}
	file := os.join_path(tmp, 'propagation_test.w', a)
	os.write_file(file, "fn fails() !int {\n\treturn error('boom')\n}\n\nfn maybe() ?int {\n\treturn none\n}\n\nfn test_result() {\n\tn := fails()!\n\tassert n == 1\n}\n\nfn test_option() {\n\tm := maybe()?\n\tassert m == 1\n}\n\nfn test_ok() {\n\tassert true\n}\n", a) or {
		panic(err.msg())
	}
	res := run_w(w_bin, 'test ${os.quoted_path(file, a)}'@(a), a)
	assert res.exit_code == 1
	assert res.output.contains('${file}:10: ✗ fn test_result'@(a))
	assert res.output.contains('> failed propagation with error: boom')
	assert res.output.contains('${file}:15: ✗ fn test_option'@(a))
	assert res.output.contains('> failed propagation with error: none')
	// test ends at failed propagation and the following `assert` should not run
	assert !res.output.contains('> assert')
	assert res.output.contains('2 of 3 test fns failed')
}

fn test_wlang_test_reports_script_failures() {
	a := context.temp_allocator
	w_bin := wlang_bin(a)
	tmp := tmp_dir('wtest_failing_script', a)
	os.mkdir_all(tmp, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(tmp, a) or {}
	}
	file := os.join_path(tmp, 'failing_script_test.w', a)
	os.write_file(file, "x := 2\nassert x == 2\nassert x == 3, 'msg'\nprintln('not reached')\n", a) or {
		panic(err.msg())
	}
	res := run_w(w_bin, 'test ${os.quoted_path(file, a)}'@(a), a)
	assert res.exit_code == 1
	assert res.output.contains('${file}:3: ✗ script'@(a))
	assert res.output.contains('> assert x == 3')
	assert res.output.contains('Left value: 2')
	assert res.output.contains('Right value: 3')
	assert res.output.contains('Message: msg')
	assert !res.output.contains('not reached')
	assert res.output.contains('1 failed, 0 passed, 0 skipped, 1 total')
}

fn test_wlang_test_rejects_main() {
	a := context.temp_allocator
	w_bin := wlang_bin(a)
	tmp := tmp_dir('wtest_main', a)
	os.mkdir_all(tmp, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(tmp, a) or {}
	}
	file := os.join_path(tmp, 'main_test.w', a)
	os.write_file(file, 'fn main() {\n\tassert 1 == 1\n}\n', a) or { panic(err.msg()) }
	res := run_w(w_bin, 'test ${os.quoted_path(file, a)}'@(a), a)
	assert res.exit_code == 1
	assert res.output.contains('a `_test.w` file must not contain `fn main`')
}

fn test_wlang_test_enforces_script_test_naming() {
	a := context.temp_allocator
	w_bin := wlang_bin(a)
	tmp := tmp_dir('wtest_script_naming', a)
	os.mkdir_all(tmp, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(tmp, a) or {}
	}
	script := os.join_path(tmp, 'plain_test.w', a)
	os.write_file(script, 'assert 1 == 1\n', a) or { panic(err.msg()) }
	res := run_w(w_bin, 'test ${os.quoted_path(script, a)}'@(a), a)
	assert res.exit_code == 1
	assert res.output.contains('a `_test.w` file without `test_` fns must be named `*_script_test.w`')

	with_fns := os.join_path(tmp, 'fns_script_test.w', a)
	os.write_file(with_fns, 'fn test_x() {\n\tassert 1 == 1\n}\n', a) or { panic(err.msg()) }
	res2 := run_w(w_bin, 'test ${os.quoted_path(with_fns, a)}'@(a), a)
	assert res2.exit_code == 1
	assert res2.output.contains('a `_script_test.w` file must not contain `test_` fns')
}

fn test_wlang_test_checks_test_attributes() {
	a := context.temp_allocator
	w_bin := wlang_bin(a)
	tmp := tmp_dir('wtest_test_attributes', a)
	os.mkdir_all(tmp, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(tmp, a) or {}
	}
	file := os.join_path(tmp, 'attributes_test.w', a)
	os.write_file(file, '$test {\n\tbackends: cc\n}\n\nfn test_x() {}\n', a) or { panic(err.msg()) }
	res := run_w(w_bin, 'test ${os.quoted_path(file, a)}'@(a), a)
	assert res.exit_code == 1
	assert res.output.contains('${file}: unknown backend `cc` in `$test {}` key `backends`, use `vm`, `c` and/or `jit`'@(a))
	res_run := run_w(w_bin, '-b vm run ${os.quoted_path(file, a)}'@(a), a)
	assert res_run.exit_code == 1
	assert res_run.output.contains('unknown backend `cc` in `$test {}` key `backends`, use `vm`, `c` and/or `jit`')

	os.write_file(file, '$test {\n\tretry: 1\n\tretry: 2\n}\n\nfn test_x() {}\n', a) or { panic(err.msg()) }
	res_dup_key := run_w(w_bin, '-b vm run ${os.quoted_path(file, a)}'@(a), a)
	assert res_dup_key.exit_code == 1
	assert res_dup_key.output.contains('duplicate `$test {}` key `retry`')

	os.write_file(file, '$test {\n\tretry: 1\n}\n\n$test {\n\tskip: x\n}\n\nfn test_x() {}\n', a) or {
		panic(err.msg())
	}
	res_dup := run_w(w_bin, '-b vm run ${os.quoted_path(file, a)}'@(a), a)
	assert res_dup.exit_code == 1
	assert res_dup.output.contains('a `_test.w` file can only have one `$test {}` block')
}
