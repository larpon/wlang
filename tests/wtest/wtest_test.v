import os
import w.build

const c_project_root = os.real_path(@VMODROOT)

fn testsuite_begin() {
	// Allow tests to use their own `w_for_wtest`
	os.unsetenv('W_EXE')
}

// BUG: due to V's internal memory leaks being too much for this usecase we explicity build a GC version for this...
// It will all go away once tests are fully migrated to pure W :)
fn build_w_for_wtest() string {
	return build.w(name: 'w_for_wtest', vflags: ['-gc', 'boehm']) or { panic(err) }
}

// TODO: should eventually be removed so only a `wlang test .` for the whole project is necessary :)

// fn test_wlang_test() {
// 	w_bin := build_w_for_wtest()
// 	res := os.execute('cd ${os.quoted_path(c_project_root)} && ${os.quoted_path(w_bin)} test .')
// 	println(res.output)
// 	assert res.exit_code == 0
// }

fn test_wlang_test_reports_failures() {
	w_bin := build_w_for_wtest()
	tmp := os.join_path(os.vtmp_dir(), 'wtest_failing')
	os.mkdir_all(tmp)!
	defer {
		os.rmdir_all(tmp) or {}
	}
	file := os.join_path(tmp, 'failing_test.w')
	os.write_file(file, "fn test_ok() {\n\tassert 1 == 1\n}\n\nfn test_fail() {\n\tx := 2\n\tassert x == 3, 'msg'\n}\n")!
	res := os.execute('${os.quoted_path(w_bin)} test ${os.quoted_path(file)}')
	assert res.exit_code == 1
	assert res.output.contains('${file}:7: ✗ fn test_fail')
	assert res.output.contains('> assert x == 3')
	assert res.output.contains('Left value: 2')
	assert res.output.contains('Right value: 3')
	assert res.output.contains('Message: msg')
	assert res.output.contains('1 failed, 0 passed, 0 skipped, 1 total')
}

fn test_wlang_test_reports_script_failures() {
	w_bin := build_w_for_wtest()
	tmp := os.join_path(os.vtmp_dir(), 'wtest_failing_script')
	os.mkdir_all(tmp)!
	defer {
		os.rmdir_all(tmp) or {}
	}
	file := os.join_path(tmp, 'failing_script_test.w')
	os.write_file(file, "x := 2\nassert x == 2\nassert x == 3, 'msg'\nprintln('not reached')\n")!
	res := os.execute('${os.quoted_path(w_bin)} test ${os.quoted_path(file)}')
	assert res.exit_code == 1
	assert res.output.contains('${file}:3: ✗ script')
	assert res.output.contains('> assert x == 3')
	assert res.output.contains('Left value: 2')
	assert res.output.contains('Right value: 3')
	assert res.output.contains('Message: msg')
	assert !res.output.contains('not reached')
	assert res.output.contains('1 failed, 0 passed, 0 skipped, 1 total')
}

fn test_wlang_test_rejects_main() {
	w_bin := build_w_for_wtest()
	tmp := os.join_path(os.vtmp_dir(), 'wtest_main')
	os.mkdir_all(tmp)!
	defer {
		os.rmdir_all(tmp) or {}
	}
	file := os.join_path(tmp, 'main_test.w')
	os.write_file(file, 'fn main() {\n\tassert 1 == 1\n}\n')!
	res := os.execute('${os.quoted_path(w_bin)} test ${os.quoted_path(file)}')
	assert res.exit_code == 1
	assert res.output.contains('a `_test.w` file must not contain `fn main`')
}

fn test_wlang_test_enforces_script_test_naming() {
	w_bin := build_w_for_wtest()
	tmp := os.join_path(os.vtmp_dir(), 'wtest_script_naming')
	os.mkdir_all(tmp)!
	defer {
		os.rmdir_all(tmp) or {}
	}
	script := os.join_path(tmp, 'plain_test.w')
	os.write_file(script, 'assert 1 == 1\n')!
	res := os.execute('${os.quoted_path(w_bin)} test ${os.quoted_path(script)}')
	assert res.exit_code == 1
	assert res.output.contains('a `_test.w` file without `test_` fns must be named `*_script_test.w`')

	with_fns := os.join_path(tmp, 'fns_script_test.w')
	os.write_file(with_fns, 'fn test_x() {\n\tassert 1 == 1\n}\n')!
	res2 := os.execute('${os.quoted_path(w_bin)} test ${os.quoted_path(with_fns)}')
	assert res2.exit_code == 1
	assert res2.output.contains('a `_script_test.w` file must not contain `test_` fns')
}

fn test_wlang_test_checks_test_attributes() {
	w_bin := build_w_for_wtest()
	tmp := os.join_path(os.vtmp_dir(), 'wtest_test_attributes')
	os.mkdir_all(tmp)!
	defer {
		os.rmdir_all(tmp) or {}
	}
	file := os.join_path(tmp, 'attributes_test.w')
	os.write_file(file, '\$test {\n\tbackends: cc\n}\n\nfn test_x() {}\n')!
	res := os.execute('${os.quoted_path(w_bin)} test ${os.quoted_path(file)}')
	assert res.exit_code == 1
	assert res.output.contains('${file}: unknown backend `cc` in `\$test {}` key `backends`, use `vm`, `c` or both')
	res_run := os.execute('${os.quoted_path(w_bin)} run ${os.quoted_path(file)}')
	assert res_run.exit_code == 1
	assert res_run.output.contains('unknown backend `cc` in `\$test {}` key `backends`, use `vm`, `c` or both')

	os.write_file(file, '\$test {\n\tretry: 1\n\tretry: 2\n}\n\nfn test_x() {}\n')!
	res_dup_key := os.execute('${os.quoted_path(w_bin)} run ${os.quoted_path(file)}')
	assert res_dup_key.exit_code == 1
	assert res_dup_key.output.contains('duplicate `\$test {}` key `retry`')

	os.write_file(file, '\$test {\n\tretry: 1\n}\n\n\$test {\n\tskip: x\n}\n\nfn test_x() {}\n')!
	res_dup := os.execute('${os.quoted_path(w_bin)} run ${os.quoted_path(file)}')
	assert res_dup.exit_code == 1
	assert res_dup.output.contains('a `_test.w` file can only have one `\$test {}` block')
}
