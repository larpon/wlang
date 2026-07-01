import os
import w.build

fn build_w() string {
	return build.w(name: 'w_arguments_test') or { panic(err) }
}

fn test_arguments_picks_up_args() {
	w_bin := build_w()
	code := 'fn main() { for a in arguments() { println(a) } }'
	res := os.execute('"${w_bin}" -e \'${code}\' alpha beta gamma')
	assert res.exit_code == 0, res.output
	assert res.output == 'wlang\nalpha\nbeta\ngamma\n', res.output
}

fn test_arguments_none() {
	w_bin := build_w()
	code := 'fn main() { a := arguments() println(a.len) }'
	res := os.execute('"${w_bin}" -e \'${code}\'')
	assert res.exit_code == 0, res.output
	assert res.output == '1\n', res.output
}

fn test_arguments_file() {
	w_bin := build_w()
	w_file := os.join_path(os.vtmp_dir(), 'w_arguments_file_mode.w')
	os.write_file(w_file, 'fn main() {
	a := arguments()
	println(a[1])
	println(a[2])
}') or {
		panic(err)
	}
	defer {
		os.rm(w_file) or {}
	}
	res := os.execute('"${w_bin}" run "${w_file}" one two')
	assert res.exit_code == 0, res.output
	assert res.output == 'one\ntwo\n', res.output
}

fn test_bare_file_without_run_errors() {
	w_bin := build_w()
	w_file := os.join_path(os.vtmp_dir(), 'w_bare_file_mode.w')
	os.write_file(w_file, 'fn main() { println("hi") }') or { panic(err) }
	defer {
		os.rm(w_file) or {}
	}
	res := os.execute('"${w_bin}" "${w_file}"')
	assert res.exit_code != 0, 'expected non-zero exit for bare file invocation, got:\n${res.output}'
	assert res.output.contains('use `wlang run <file.w>` to build and run W programs'), res.output
}

fn test_flags_after_run_error() {
	w_bin := build_w()
	w_file := os.join_path(os.vtmp_dir(), 'w_flags_after_run.w')
	os.write_file(w_file, 'fn main() { println("hi") }') or { panic(err) }
	defer {
		os.rm(w_file) or {}
	}

	r1 := os.execute('"${w_bin}" run -e \'println(1)\'')
	assert r1.exit_code != 0, 'expected non-zero exit for `run -e`, got:\n${r1.output}'
	assert r1.output.contains('flags must appear before `run`'), r1.output

	r2 := os.execute('"${w_bin}" run --dump "${w_file}"')
	assert r2.exit_code != 0, 'expected non-zero exit for `run --dump`, got:\n${r2.output}'
	assert r2.output.contains('flags must appear before `run`'), r2.output
}

fn test_dash_program_args_after_input_pass_through() {
	w_bin := build_w()
	code := 'fn main() { for a in arguments() { println(a) } }'
	res := os.execute('"${w_bin}" run \'${code}\' --verbose -x foo')
	assert res.exit_code == 0, res.output
	assert res.output == 'wlang\n--verbose\n-x\nfoo\n', res.output
}
