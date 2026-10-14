import os
import w.build

const c_project_root = os.real_path(@VMODROOT)

// TODO: should eventually be removed so only a `wlang test .` for the whole project is necessary :)

fn test_wlang_test() {
	w_bin := build.w(name: 'w_for_wtest') or { panic(err) }
	res := os.execute('cd ${os.quoted_path(c_project_root)} && ${os.quoted_path(w_bin)} test .')
	println(res.output)
	assert res.exit_code == 0
}

fn test_wlang_test_reports_failures() {
	w_bin := build.w(name: 'w_for_wtest') or { panic(err) }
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
	w_bin := build.w(name: 'w_for_wtest') or { panic(err) }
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
	w_bin := build.w(name: 'w_for_wtest') or { panic(err) }
	tmp := os.join_path(os.vtmp_dir(), 'wtest_main')
	os.mkdir_all(tmp)!
	defer {
		os.rmdir_all(tmp) or {}
	}
	file := os.join_path(tmp, 'main_test.w')
	os.write_file(file, 'fn main() {\n\tassert 1 == 1\n}\n')!
	res := os.execute('${os.quoted_path(w_bin)} test ${os.quoted_path(file)}')
	assert res.exit_code == 1
	assert res.output.contains('a `_test.w` file must not declare `fn main`')
}
