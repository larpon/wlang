import os
import vxt

const c_cmd_root_path = os.join_path(os.real_path(@VMODROOT), 'cmd')

fn build_w() string {
	v_exe := vxt.vexe()
	assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'

	w_source := os.join_path(c_cmd_root_path, 'w.v')
	w_bin := os.join_path(os.vtmp_dir(), 'w_defines_test')
	build_res := os.execute('${v_exe} "${w_source}" -o "${w_bin}"')
	assert build_res.exit_code == 0, 'failed to build w:\n${build_res.output}'
	assert os.is_executable(w_bin), 'w binary not found at ${w_bin}'

	return w_bin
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
		name:     'bare -d flag takes true branch'
		defines:  ['-d', 'myflag']
		code:     r'fn main() { $if myflag { println("yes") } $else { println("no") } }'
		expected: 'yes\n'
	},
	DefineCase{
		name:     'bare -d flag=false takes else branch'
		defines:  ['-d', 'myflag=false']
		code:     r'fn main() { $if myflag { println("yes") } $else { println("no") } }'
		expected: 'no\n'
	},
	DefineCase{
		name:     'const false takes else branch'
		defines:  []
		code:     r'myflag :: false
fn main() { $if myflag { println("yes") } $else { println("no") } }'
		expected: 'no\n'
	},
	DefineCase{
		name:     'undefined @d in untaken branch uses default'
		defines:  []
		code:     r'$if timeout { game_timeout :: @d.timeout } $else { game_timeout :: 10 }
fn main() { println(game_timeout) }'
		expected: '10\n'
	},
	DefineCase{
		name:     'defined @d in taken branch uses override'
		defines:  ['-d', 'timeout=5']
		code:     r'$if timeout { game_timeout :: @d.timeout } $else { game_timeout :: 10 }
fn main() { println(game_timeout) }'
		expected: '5\n'
	},
	DefineCase{
		name:     'else-if chain: first flag set'
		defines:  ['-d', 'a']
		code:     r'fn main() { $if a { println("a") } $else $if b { println("b") } $else { println("none") } }'
		expected: 'a\n'
	},
	DefineCase{
		name:     'else-if chain: second flag set'
		defines:  ['-d', 'b']
		code:     r'fn main() { $if a { println("a") } $else $if b { println("b") } $else { println("none") } }'
		expected: 'b\n'
	},
	DefineCase{
		name:     'else-if chain: no flags set'
		defines:  []
		code:     r'fn main() { $if a { println("a") } $else $if b { println("b") } $else { println("none") } }'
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
		code:     r'x :: $if myflag { 42 } $else { 0 }; fn main() { println(x) }'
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
		code:     r'x :: $if timeout { @d.timeout } $else { 10 }; fn main() { println(x) }'
		expected: '10\n'
	},
	DefineCase{
		name:     r'inline $if expr: defined @d in taken branch'
		defines:  ['-d', 'timeout=5']
		code:     r'x :: $if timeout { @d.timeout } $else { 10 }; fn main() { println(x) }'
		expected: '5\n'
	},
]

fn run_cases(w_bin string, cases []DefineCase, use_e_flag bool) {
	mut errs := []string{}
	for case in cases {
		mut args := ['"${w_bin}"']
		for d in case.defines {
			args << '"${d}"'
		}
		if use_e_flag {
			args << "-e '${case.code}'"
		} else {
			args << '"${case.code}"'
		}
		cmd := args.join(' ')
		res := os.execute(cmd)
		if res.exit_code != 0 {
			errs << '${case.name}: exit code ${res.exit_code}\n${res.output}'
			continue
		}
		if res.output != case.expected {
			errs << '${case.name}:\n  expected: ${case.expected.trim_space()}\n  actual:   ${res.output.trim_space()}'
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

fn test_undefined_define_error() {
	w_bin := build_w()

	res := os.execute('"${w_bin}" "println(@d.missing)"')
	assert res.exit_code != 0, 'expected non-zero exit for undefined define'
	assert res.output.contains('undefined compile-time define `@d.missing`'), 'expected error message about undefined define, got: ${res.output}'
	eprintln('[OK] undefined define error')
}
