$import os
$import w.test.build

struct DirInputCase {
	dir       string
	files     []string
	cwd_dir   bool // run `wlang run .` in `dir`
	exit_code int
	output    string
}

fn test_dir_input_resolves_main_file() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_dir_input_test', allocator: a) or { panic(err.msg()) }

	cases := [
		DirInputCase{dir: 'with_main', files: ['app.w', 'main.w'], output: 'main.w'},
		DirInputCase{dir: 'one_main', files: ['app.w', 'app_test.w'], output: 'app.w'},
		DirInputCase{dir: 'cwd', files: ['main.w'], cwd_dir: true, output: 'main.w'},
		DirInputCase{dir: 'two_mains', files: ['a.w', 'b.w'], exit_code: 64, output: 'several `.w` files with a `fn main()` found'},
		DirInputCase{dir: 'no_main', exit_code: 64, output: 'no `main.w` or `.w` file with a `fn main()` found'},
	]

	// NOTE: PID to keep VM, JIT and C run separate
	base := os.join_path(os.w_tmp_dir(a), '${os.getpid()}_w_dir_input_test'@(a), a)
	os.rmdir_all(base, a) or {}
	defer {
		os.rmdir_all(base, a) or {}
	}
	errs := []string{@allocator: a}
	for dir_case in cases {
		dir := os.join_path(base, dir_case.dir, a)
		os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
		for file in dir_case.files {
			os.write_file(os.join_path(dir, file, a), 'fn main() {\n\tprintln("${file}")\n}\n'@(a), a) or {
				panic(err.msg())
			}
		}
		cmd := if dir_case.cwd_dir {
			'cd "${dir}" && "${w_bin}" -b vm run .'@(a)
		} else {
			'"${w_bin}" -b vm run "${dir}"'@(a)
		}
		res := os.execute(cmd, a)
		if res.exit_code != dir_case.exit_code {
			errs << 'command `${cmd}`: expected exit code ${dir_case.exit_code}, got ${res.exit_code}\n${res.output}'@(a)
			continue
		}
		is_ok := if dir_case.exit_code == 0 {
			res.output.trim_space(a) == dir_case.output
		} else {
			res.output.contains(dir_case.output)
		}
		if !is_ok {
			errs << 'command `${cmd}`: expected "${dir_case.output}", got "${res.output.trim_space(a)}"'@(a)
			continue
		}
		eprintln('[OK] ${dir_case.dir}'@(a))
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} directory input test(s) failed'
	}
}
