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
	assert res.output == 'w\nalpha\nbeta\ngamma\n', res.output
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
	res := os.execute('"${w_bin}" "${w_file}" one two')
	assert res.exit_code == 0, res.output
	assert res.output == 'one\ntwo\n', res.output
}
