$import os
$import w.test.build

// Relative `$load './x.w'` and `$import './dir' as alias` paths should always resolve relative to the file they are in.

c_rel_load_prog :: "\$load './lib.w'
\$import './mod' as mod

fn main() {
	println(lib_value() + mod.hi())
}
"

c_rel_load_lib :: "\$load './sub/deep.w'

fn lib_value() int {
	return deep_value()
}
"

c_rel_load_deep :: 'fn deep_value() int {
	return 35
}
'

c_rel_load_mod :: 'module mod

pub fn hi() int {
	return 7
}
'

struct RelLoadCase {
	cwd   string
	input string // main input (`wlang run <input>`)
}

c_rel_load_cases :: [6]RelLoadCase{
	RelLoadCase{cwd: 'proj', input: 'prog.w'},
	RelLoadCase{cwd: 'proj', input: './prog.w'},
	RelLoadCase{cwd: '.', input: 'proj/prog.w'},
	RelLoadCase{cwd: '.', input: './proj/prog.w'},
	RelLoadCase{cwd: 'proj/sub', input: '../prog.w'},
	RelLoadCase{cwd: '.', input: ''}, // empty means the absolute path of *main* input
}

fn test_relative_load_resolves_against_the_loading_file() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_relative_load_test', allocator: a) or { panic(err.msg()) }

	// NOTE: PID to keep VM and C run separate
	base := os.join_path(os.w_tmp_dir(a), '${os.getpid()}_w_relative_load_test_inputs'@(a), a)
	os.rmdir_all(base, a) or {}
	os.mkdir_all(os.join_path(base, 'proj', 'sub', a), allocator: a) or { panic(err.msg()) }
	os.mkdir_all(os.join_path(base, 'proj', 'mod', a), allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(base, a) or {}
	}
	prog := os.join_path(base, 'proj', 'prog.w', a)
	os.write_file(prog, c_rel_load_prog, a) or { panic(err.msg()) }
	os.write_file(os.join_path(base, 'proj', 'lib.w', a), c_rel_load_lib, a) or { panic(err.msg()) }
	os.write_file(os.join_path(base, 'proj', 'sub', 'deep.w', a), c_rel_load_deep, a) or { panic(err.msg()) }
	os.write_file(os.join_path(base, 'proj', 'mod', 'mod.w', a), c_rel_load_mod, a) or { panic(err.msg()) }

	errs := []string{@allocator: a}
	for load_case in c_rel_load_cases {
		dir := os.norm_path(os.join_path(base, load_case.cwd, a), a)
		input := if load_case.input == '' { os.real_path(prog, a) } else { load_case.input }
		cmd := 'cd "${dir}" && "${w_bin}" -b vm run "${input}"'@(a)
		res := os.execute(cmd, a)
		if res.exit_code != 0 {
			errs << 'command `${cmd}`: exit code ${res.exit_code}\n${res.output}'@(a)
			continue
		}
		if res.output.trim_space(a) != '42' {
			errs << 'command `${cmd}`: expected "42", got "${res.output.trim_space(a)}"'@(a)
			continue
		}
		eprintln('[OK] cwd "${load_case.cwd}", input "${load_case.input}"'@(a))
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} relative `\$load` test(s) failed'
	}
}
