import os
import w.build

// Relative `$load './x.w'` and `$import './dir' as alias` paths should always resolve relative to the file they are in.

const c_rel_load_prog = "\$load './lib.w'
\$import './mod' as mod

fn main() {
	println(lib_value() + mod.hi())
}
"

const c_rel_load_lib = "\$load './sub/deep.w'

fn lib_value() int {
	return deep_value()
}
"

const c_rel_load_deep = 'fn deep_value() int {
	return 35
}
'

const c_rel_load_mod = 'module mod

pub fn hi() int {
	return 7
}
'

struct RelLoadCase {
	cwd   string
	input string // main input (`wlang run <input>`)
}

const c_rel_load_cases = [
	RelLoadCase{'proj', 'prog.w'},
	RelLoadCase{'proj', './prog.w'},
	RelLoadCase{'.', 'proj/prog.w'},
	RelLoadCase{'.', './proj/prog.w'},
	RelLoadCase{'proj/sub', '../prog.w'},
	RelLoadCase{'.', ''}, // empty means the absolute path of *main* input
]

fn test_relative_load_resolves_against_the_loading_file() {
	w_bin := build.w(name: 'w_relative_load_test') or { panic(err) }

	base := os.join_path(os.vtmp_dir(), 'w_relative_load_test_inputs')
	os.rmdir_all(base) or {}
	os.mkdir_all(os.join_path(base, 'proj', 'sub')) or { panic(err) }
	os.mkdir_all(os.join_path(base, 'proj', 'mod')) or { panic(err) }
	defer {
		os.rmdir_all(base) or {}
	}
	prog := os.join_path(base, 'proj', 'prog.w')
	os.write_file(prog, c_rel_load_prog) or { panic(err) }
	os.write_file(os.join_path(base, 'proj', 'lib.w'), c_rel_load_lib) or { panic(err) }
	os.write_file(os.join_path(base, 'proj', 'sub', 'deep.w'), c_rel_load_deep) or { panic(err) }
	os.write_file(os.join_path(base, 'proj', 'mod', 'mod.w'), c_rel_load_mod) or { panic(err) }

	mut errs := []string{}
	for case in c_rel_load_cases {
		dir := os.norm_path(os.join_path(base, case.cwd))
		input := if case.input == '' { os.real_path(prog) } else { case.input }
		cmd := 'cd "${dir}" && "${w_bin}" run "${input}"'
		res := os.execute(cmd)
		if res.exit_code != 0 {
			errs << 'command `${cmd}`: exit code ${res.exit_code}\n${res.output}'
			continue
		}
		if res.output.trim_space() != '42' {
			errs << 'command `${cmd}`: expected "42", got "${res.output.trim_space()}"'
			continue
		}
		eprintln('[OK] cwd "${case.cwd}", input "${input}"')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} relative `\$load` test(s) failed'
	}
}
