$import os
$import w.test.build
$import w.util.jobs

c_exit_tests_path :: '${@code.dir}/exit'

struct ExitTest {
	file      string
	exit_code int
	output    string
}

fn test_cmd_exit_codes() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_cmd_exit_tests', allocator: a) or { panic(err.msg()) }

	tests := []ExitTest{@allocator: a}
	tests << ExitTest{
		file:      'exit_0.w'
		exit_code: 0
	}
	tests << ExitTest{
		file:      'exit_1.w'
		exit_code: 1
	}
	tests << ExitTest{
		file:      'exit_2.w'
		exit_code: 2
	}
	tests << ExitTest{
		file:      'exit_42.w'
		exit_code: 42
	}
	tests << ExitTest{
		file:      'exit_print_then_exit.w'
		exit_code: 3
		output:    'before exit\n'
	}

	cmds := []string{@allocator: a}
	for t in tests {
		w_file := os.join_path(c_exit_tests_path, t.file, a)
		cmds << '"${w_bin}" -b vm run "${w_file}"'@(a)
	}
	results := jobs.execute(cmds, allocator: a)

	errs := []string{@allocator: a}
	for i, t in tests {
		res := results[i]
		actual := res.output
		if res.exit_code != t.exit_code {
			errs << '${t.file}: expected exit code ${t.exit_code}, got ${res.exit_code}\n  output: ${actual.trim_space(a)}'@(a)
			continue
		}
		if actual != t.output {
			errs << '${t.file}: expected output ${t.output.trim_space(a)}, got ${actual.trim_space(a)}'@(a)
			continue
		}
		eprintln('[OK] ${t.file} (exit ${t.exit_code})'@(a))
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} exit code test(s) failed'
	}
}
