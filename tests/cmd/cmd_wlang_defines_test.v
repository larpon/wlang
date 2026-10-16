import os
import w.build
import w.util

fn build_w() string {
	return build.w(name: 'w_defines_test') or { panic(err) }
}

struct DefineCase {
	name     string
	defines  []string // e.g. ['-d', 'debug', '-d', 'count=42']
	code     string
	expected string
}

const c_define_cases = [
	DefineCase{
		name:     'implicit bool'
		defines:  ['-d', 'debug']
		code:     'println(@d.debug)'
		expected: 'true\n'
	},
	DefineCase{
		name:     'explicit bool true'
		defines:  ['-d', 'flag=true']
		code:     'println(@d.flag)'
		expected: 'true\n'
	},
	DefineCase{
		name:     'explicit bool false'
		defines:  ['-d', 'flag=false']
		code:     'println(@d.flag)'
		expected: 'false\n'
	},
	DefineCase{
		name:     'i64 value'
		defines:  ['-d', 'count=42']
		code:     'println(@d.count)'
		expected: '42\n'
	},
	DefineCase{
		name:     'negative i64 value'
		defines:  ['-d', 'offset=-10']
		code:     'println(@d.offset)'
		expected: '-10\n'
	},
	DefineCase{
		name:     'f64 value'
		defines:  ['-d', 'pi=3.14']
		code:     'println(@d.pi)'
		expected: '3.14\n'
	},
	DefineCase{
		name:     'string value'
		defines:  ['-d', 'name=hello']
		code:     'println(@d.name)'
		expected: 'hello\n'
	},
	DefineCase{
		name:     'string value with spaces'
		defines:  ['-d', 'greeting=hello world']
		code:     'println(@d.greeting)'
		expected: 'hello world\n'
	},
	DefineCase{
		name:     'multiple defines'
		defines:  ['-d', 'a=1', '-d', 'b=2']
		code:     'println(@d.a + @d.b)'
		expected: '3\n'
	},
	DefineCase{
		name:     'bool in comptime if condition'
		defines:  ['-d', 'debug']
		code:     "\$if @d.debug { println('debug on') }"
		expected: 'debug on\n'
	},
]

// Cases that use $if/$else with bare identifiers need -e with single-quoted
// shell args to prevent shell $ expansion.
const c_define_flag_cases = [
	DefineCase{
		name:     '@d flag takes true branch'
		defines:  ['-d', 'myflag']
		code:     r'fn main() { $if @d.myflag { println("yes") } $else { println("no") } }'
		expected: 'yes\n'
	},
	DefineCase{
		name:     '@d flag=false takes else branch'
		defines:  ['-d', 'myflag=false']
		code:     r'fn main() { $if @d.myflag { println("yes") } $else { println("no") } }'
		expected: 'no\n'
	},
	DefineCase{
		name:     'negated undefined @d flag takes if branch'
		defines:  []
		code:     r'fn main() { $if !@d.myflag { println("yes") } $else { println("no") } }'
		expected: 'yes\n'
	},
	DefineCase{
		name:     'negated defined @d flag takes else branch'
		defines:  ['-d', 'myflag']
		code:     r'fn main() { $if !@d.myflag { println("yes") } $else { println("no") } }'
		expected: 'no\n'
	},
	DefineCase{
		name:     'undefined @d flags OR-ed take else branch'
		defines:  []
		code:     r'fn main() { $if @d.a || @d.b { println("yes") } $else { println("no") } }'
		expected: 'no\n'
	},
	DefineCase{
		name:     'defined @d flag AND negated undefined @d flag take if branch'
		defines:  ['-d', 'a']
		code:     r'fn main() { $if @d.a && !@d.b { println("yes") } $else { println("no") } }'
		expected: 'yes\n'
	},
	DefineCase{
		name:     'const false takes else branch'
		defines:  []
		code:     r'myflag :: false
fn main() { $if myflag { println("yes") } $else { println("no") } }'
		expected: 'no\n'
	},
	DefineCase{
		name:     'undefined @d in untaken branch uses default expression variant'
		defines:  []
		code:     r'game_timeout :: $if @d.timeout { @d.timeout } $else { 10 }
fn main() { println(game_timeout) }'
		expected: '10\n'
	},
	DefineCase{
		name:     'undefined @d in untaken branch uses default statement variant'
		defines:  []
		code:     r'$if @d.timeout { game_timeout :: @d.timeout } $else { game_timeout :: 10 }
fn main() { println(game_timeout) }'
		expected: '10\n'
	},
	DefineCase{
		name:     'defined @d in taken branch uses override expression variant'
		defines:  ['-d', 'timeout=5']
		code:     r'game_timeout :: $if @d.timeout { @d.timeout } $else { 10 }
fn main() { println(game_timeout) }'
		expected: '5\n'
	},
	DefineCase{
		name:     'defined @d in taken branch uses override statement variant'
		defines:  ['-d', 'timeout=5']
		code:     r'$if @d.timeout { game_timeout :: @d.timeout } $else { game_timeout :: 10 }
fn main() { println(game_timeout) }'
		expected: '5\n'
	},
	DefineCase{
		name:     'else-if chain: first flag set'
		defines:  ['-d', 'a']
		code:     r'fn main() { $if @d.a { println("a") } $else $if @d.b { println("b") } $else { println("none") } }'
		expected: 'a\n'
	},
	DefineCase{
		name:     'else-if chain: second flag set'
		defines:  ['-d', 'b']
		code:     r'fn main() { $if @d.a { println("a") } $else $if @d.b { println("b") } $else { println("none") } }'
		expected: 'b\n'
	},
	DefineCase{
		name:     'else-if chain: no flags set'
		defines:  []
		code:     r'fn main() { $if @d.a { println("a") } $else $if @d.b { println("b") } $else { println("none") } }'
		expected: 'none\n'
	},
	DefineCase{
		name:     r'inline $if expr: true branch'
		defines:  []
		code:     r'x :: $if true { 10 } $else { 20 }; fn main() { println(x) }'
		expected: '10\n'
	},
	DefineCase{
		name:     r'inline $if expr: false branch'
		defines:  []
		code:     r'x :: $if false { 10 } $else { 20 }; fn main() { println(x) }'
		expected: '20\n'
	},
	DefineCase{
		name:     r'inline $if expr: -d flag'
		defines:  ['-d', 'myflag']
		code:     r'x :: $if @d.myflag { 42 } $else { 0 }; fn main() { println(x) }'
		expected: '42\n'
	},
	DefineCase{
		name:     r'inline $if expr: const condition'
		defines:  []
		code:     r'mode :: 2; x :: $if mode == 1 { 10 } $else { 20 }; fn main() { println(x) }'
		expected: '20\n'
	},
	DefineCase{
		name:     r'inline $if expr: undefined @d in untaken branch'
		defines:  []
		code:     r'x :: $if @d.timeout { @d.timeout } $else { 10 }; fn main() { println(x) }'
		expected: '10\n'
	},
	DefineCase{
		name:     r'inline $if expr: defined @d in taken branch'
		defines:  ['-d', 'timeout=5']
		code:     r'x :: $if @d.timeout { @d.timeout } $else { 10 }; fn main() { println(x) }'
		expected: '5\n'
	},
	DefineCase{
		name:     r'fixed-size array sized by integer @d define'
		defines:  ['-d', 'fixed_size_array=3']
		code:     r'fn (fs [@d.fixed_size_array]int) sum() int { s := 0; for i in 0 .. @d.fixed_size_array { s += fs[i] } return s }
fn main() { a := [@d.fixed_size_array]int{init: 1}; println(a.len); println(a.sum()) }'
		expected: '3\n3\n'
	},
]

fn run_cases(w_bin string, cases []DefineCase, use_e_flag bool) {
	mut jobs := []util.ShellJob{cap: cases.len}
	for case in cases {
		mut args := ['"${w_bin}"']
		for d in case.defines {
			args << '"${d}"'
		}
		args << if use_e_flag { "-e '${case.code}'" } else { 'run "${case.code}"' }
		jobs << util.ShellJob{
			cmd: args
		}
	}
	results := util.run_jobs(jobs, collect: true) or { panic(err.msg()) }

	mut errs := []string{}
	for i, job_res in results {
		case := cases[i]
		if job_res.result.exit_code != 0 {
			errs << '${case.name}: exit code ${job_res.result.exit_code}\n${job_res.result.output}'
			continue
		}
		if job_res.result.output != case.expected {
			errs << '${case.name}:\n  expected: ${case.expected.trim_space()}\n  actual:   ${job_res.result.output.trim_space()}'
			continue
		}
		eprintln('[OK] ${case.name}')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} define test(s) failed'
	}
}

fn test_defines() {
	run_cases(build_w(), c_define_cases, false)
}

fn test_comptime_define_flags() {
	run_cases(build_w(), c_define_flag_cases, true)
}

fn test_wflags_env() {
	w_bin := build_w()
	probe := r'fn main() { $if @d.wf_probe { println("yes") } $else { println("no") } println(@d.mode) }'

	mut errs := []string{}
	// `W_FLAGS` tokens parse like CLI flags. E.g. sets the define and a key=value
	r1 := os.execute('W_FLAGS="-d wf_probe -d mode=5" "${w_bin}" -e \'${probe}\'')
	if r1.output != 'yes\n5\n' {
		errs << 'W_FLAGS define+value: got `${r1.output.trim_space()}` (exit ${r1.exit_code})'
	}
	// Explicit CLI `-d` overrides a `W_FLAGS` define
	r2 := os.execute('W_FLAGS="-d mode=5" "${w_bin}" -d mode=9 -e \'${probe}\'')
	if r2.output != 'no\n9\n' {
		errs << 'CLI overrides W_FLAGS: got `${r2.output.trim_space()}` (exit ${r2.exit_code})'
	}
	// Empty `W_FLAGS` behaves like no flag
	neutral_probe := r'fn main() { $if @d.wf_probe { println("yes") } $else { println("no") } }'
	r3 := os.execute('W_FLAGS="" "${w_bin}" -e \'${neutral_probe}\'')
	if r3.output != 'no\n' {
		errs << 'empty W_FLAGS: got `${r3.output.trim_space()}` (exit ${r3.exit_code})'
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} W_FLAGS test(s) failed'
	}
	eprintln('[OK] W_FLAGS env var')
}

struct DefineOutputCase {
	file    string   // `.w` file under tests/cmd/wlang/defines/ (paired with a `.txt`)
	defines []string // e.g. ['-d', 'trace_allocators']
}

const c_define_output_cases = [
	DefineOutputCase{
		file:    'trace_allocators_labels.w'
		defines: ['-d', 'trace_allocators']
	},
	DefineOutputCase{
		file:    'define_value_read_in_loaded_file.w'
		defines: ['-d', 'cut_off=3']
	},
	// NOTE: the above file `$load` this one
	DefineOutputCase{
		file:    'loaded_const_in_string_inter.w'
		defines: ['-d', 'cut_off=3']
	},
	DefineOutputCase{
		file:    'module_global_unused_call_dropped.w'
		defines: ['-d', 'unused_init_panics']
	},
]

fn test_defines_output() {
	w_bin := build_w()
	defines_dir := os.real_path(os.join_path(@VMODROOT, 'tests', 'cmd', 'wlang', 'defines'))

	cased_files := c_define_output_cases.map(it.file)
	w_files := os.walk_ext(defines_dir, '.w')
	assert w_files.len > 0, 'no .w test files found in ${defines_dir}'
	mut uncased := []string{}
	for w_file in w_files {
		if os.file_name(w_file) !in cased_files {
			uncased << os.file_name(w_file)
		}
	}
	assert uncased.len == 0, 'defines/ .w file(s) without a DefineOutputCase: ${uncased.join(', ')}'

	mut errs := []string{}
	for case in c_define_output_cases {
		w_file := os.join_path(defines_dir, case.file)
		expected := os.read_file(w_file.trim_right('.w') + '.txt') or {
			panic('${case.file}: failed to read .txt file: ${err.msg()}')
		}
		mut args := ['"${w_bin}"']
		for d in case.defines {
			args << '"${d}"'
		}
		args << 'run'
		args << '"${w_file}"'
		res := os.execute(args.join(' '))
		if res.exit_code != 0 {
			errs << '${case.file}: exit code ${res.exit_code}\n${res.output}'
			continue
		}
		if res.output != expected {
			errs << '${case.file}:\n  expected: ${expected.trim_space()}\n  actual:   ${res.output.trim_space()}'
			continue
		}
		eprintln('[OK] defines output: ${case.file}')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} defines output test(s) failed'
	}
}

fn test_undefined_define_error() {
	w_bin := build_w()

	res := os.execute('"${w_bin}" run "println(@d.missing)"')
	assert res.exit_code != 0, 'expected non-zero exit for undefined define'
	assert res.output.contains('undefined compile-time define `@d.missing`'), 'expected error message about undefined define, got: ${res.output}'
	eprintln('[OK] undefined define error')
}

fn test_compile_time_if_top_level() {
	w_bin := build_w()
	test_file := os.real_path('tests/common/compile_time_if_top_level_test.w')

	cases := [
		DefineCase{
			name:     'mode unset (resolves to 0; func else)'
			defines:  []
			code:     ''
			expected: '18\n'
		},
		DefineCase{
			name:     'mode=1 (top-level if-stmt body fires on linux; func else)'
			defines:  ['-d', 'mode=1']
			code:     ''
			expected: '18\n'
		},
		DefineCase{
			name:     'mode=2 (top-level if-stmt cond true; func else)'
			defines:  ['-d', 'mode=2']
			code:     ''
			expected: '18\n'
		},
		DefineCase{
			name:     'mode=3 (top-level if-stmt fires on linux only; func else)'
			defines:  ['-d', 'mode=3']
			code:     ''
			expected: '18\n'
		},
		DefineCase{
			name:     'mode=4 (else-if mode==4 imports math; func else)'
			defines:  ['-d', 'mode=4']
			code:     ''
			expected: '18\n'
		},
		DefineCase{
			name:     'mode=5 (mode>0 loads ../parser/loaded.w; func else)'
			defines:  ['-d', 'mode=5']
			code:     ''
			expected: '18\n'
		},
		DefineCase{
			name:     'mode=7 (level body; func else)'
			defines:  ['-d', 'mode=7']
			code:     ''
			expected: '18\n'
		},
		DefineCase{
			name:     'mode=8 (func body taken; nested if-as-tail picks fn(n){n+10})'
			defines:  ['-d', 'mode=8']
			code:     ''
			expected: '30\n'
		},
		DefineCase{
			name:     'mode=9 (level body taken; func else)'
			defines:  ['-d', 'mode=9']
			code:     ''
			expected: '18\n'
		},
	]

	mut jobs := []util.ShellJob{cap: cases.len}
	for case in cases {
		mut args := ['"${w_bin}"']
		for d in case.defines {
			args << '"${d}"'
		}
		args << 'run'
		args << '"${test_file}"'
		jobs << util.ShellJob{
			cmd: args
		}
	}
	results := util.run_jobs(jobs, collect: true) or { panic(err.msg()) }

	mut errs := []string{}
	for i, job_res in results {
		case := cases[i]
		if job_res.result.exit_code != 0 {
			errs << '${case.name}: exit ${job_res.result.exit_code}\n${job_res.result.output}'
			continue
		}
		if job_res.result.output != case.expected {
			errs << '${case.name}: expected `${case.expected.trim_space()}`, got `${job_res.result.output.trim_space()}`'
		}
		eprintln('[OK] ${case.name}')
	}
	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} compile_time_if_top_level case(s) failed'
	}
}

fn test_bare_if_for_define_errors() {
	w_bin := build_w()

	// `$if myflag` with `myflag` declared via `-d` is not allowed.
	res := os.execute('"${w_bin}" "-d" "myflag" -e \'fn main() { \$if myflag { println("yes") } \$else { println("no") } }\'')
	assert res.exit_code != 0, 'expected non-zero exit for bare \$if with -d flag'
	assert res.output.contains('`\$if myflag { ... }` is not allowed'), 'expected error message hinting `\$if @d.myflag`, got: ${res.output}'
	eprintln('[OK] bare \$if with -d flag is rejected')
}

struct NestedIfDeclCase {
	name     string
	file     string // `.w` file under tests/common/
	defines  []string
	expected string
}

const c_nested_if_decl_cases = [
	NestedIfDeclCase{
		name:     'program: pick unset'
		file:     'compile_time_if_nested_decls_test.w'
		defines:  []
		expected: 'off\ntag off\n0\n.two\n3\nthree levels\n'
	},
	NestedIfDeclCase{
		name:     'program: pick=a'
		file:     'compile_time_if_nested_decls_test.w'
		defines:  ['-d', 'pick=a']
		expected: 'a\ntag a\n1\n.two\n3\nthree levels\n'
	},
	NestedIfDeclCase{
		name:     'program: pick=b'
		file:     'compile_time_if_nested_decls_test.w'
		defines:  ['-d', 'pick=b']
		expected: 'b\ntag b\n2\n.two\n3\nthree levels\n'
	},
	NestedIfDeclCase{
		name:     'module: pick unset'
		file:     'compile_time_if_nested_decls_module_test.w'
		defines:  []
		expected: 'mod off\nitem off\n4\n'
	},
	NestedIfDeclCase{
		name:     'module: pick=a'
		file:     'compile_time_if_nested_decls_module_test.w'
		defines:  ['-d', 'pick=a']
		expected: 'mod a\nitem a\n4\n'
	},
	NestedIfDeclCase{
		name:     'module: pick=b'
		file:     'compile_time_if_nested_decls_module_test.w'
		defines:  ['-d', 'pick=b']
		expected: 'mod b\nitem b\n4\n'
	},
	NestedIfDeclCase{
		name:     '\$load: pick unset'
		file:     'compile_time_if_nested_decls_load_test.w'
		defines:  []
		expected: 'loaded off\nloaded item off\n5\n'
	},
	NestedIfDeclCase{
		name:     '\$load: pick=a'
		file:     'compile_time_if_nested_decls_load_test.w'
		defines:  ['-d', 'pick=a']
		expected: 'loaded a\nloaded item a\n5\n'
	},
	NestedIfDeclCase{
		name:     '\$load: pick=b'
		file:     'compile_time_if_nested_decls_load_test.w'
		defines:  ['-d', 'pick=b']
		expected: 'loaded b\nloaded item b\n5\n'
	},
]

fn test_compile_time_if_nested_decls() {
	w_bin := build_w()

	mut jobs := []util.ShellJob{cap: c_nested_if_decl_cases.len}
	for case in c_nested_if_decl_cases {
		w_file := os.real_path(os.join_path(@VMODROOT, 'tests', 'common', case.file))
		mut args := ['"${w_bin}"']
		for d in case.defines {
			args << '"${d}"'
		}
		args << 'run'
		args << '"${w_file}"'
		jobs << util.ShellJob{
			cmd: args
		}
	}
	results := util.run_jobs(jobs, collect: true) or { panic(err.msg()) }

	mut errs := []string{}
	for i, job_res in results {
		case := c_nested_if_decl_cases[i]
		if job_res.result.exit_code != 0 {
			errs << '${case.name}: exit ${job_res.result.exit_code}\n${job_res.result.output}'
			continue
		}
		if job_res.result.output != case.expected {
			errs << '${case.name}:\n  expected: ${case.expected.trim_space()}\n  actual:   ${job_res.result.output.trim_space()}'
			continue
		}
		eprintln('[OK] nested \$if decls: ${case.name}')
	}
	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} nested \$if decl case(s) failed'
	}
}
