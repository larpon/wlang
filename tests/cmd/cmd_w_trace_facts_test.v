import os
import vxt

const c_cmd_root_path = os.join_path(os.real_path(@VMODROOT), 'cmd')

fn build_w_trace_facts() string {
	v_exe := vxt.vexe()
	assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'

	w_source := os.join_path(c_cmd_root_path, 'w.v')
	w_bin := os.join_path(os.vtmp_dir(), 'w_trace_facts_test')
	build_res := os.execute('${v_exe} -d trace_facts "${w_source}" -o "${w_bin}"')
	assert build_res.exit_code == 0, 'failed to build w with -d trace_facts:\n${build_res.output}'
	assert os.is_executable(w_bin), 'w binary not found at ${w_bin}'

	return w_bin
}

struct TraceFactsCase {
	name           string
	code           string
	expected_lines []string // substrings that must appear in output
}

const c_trace_facts_cases = [
	TraceFactsCase{
		name:           'script_int_var'
		code:           'x := 42
println(x)'
		expected_lines: [
			'Var in "global.main" "x" as (Primitive): int',
		]
	},
	TraceFactsCase{
		name:           'fn_main_int_var'
		code:           'fn main() {
	y := 10
	println(y)
}'
		expected_lines: [
			'scope:new) "global.main.main"',
			'Type in "global.main" "main" as (FnType): fn ()',
			'Var in "global.main.main" "y" as (Primitive): int',
		]
	},
	TraceFactsCase{
		name:           'fn_with_params'
		code:           'fn add(a int, b int) int { return a + b }
println(add(3, 4))'
		expected_lines: [
			'scope:new) "global.main.add"',
			'Var in "global.main.add" "a" as (Primitive): int',
			'Var in "global.main.add" "b" as (Primitive): int',
			'Type in "global.main" "add" as (FnType): fn (a int, b int) int',
		]
	},
	TraceFactsCase{
		name:           'const_decl'
		code:           'magic :: 7
println(magic)'
		expected_lines: [
			'Var in "global.main" "magic" as (Primitive): int',
		]
	},
	TraceFactsCase{
		name:           'fn_main_string_var'
		code:           'fn main() {
	s := "hello"
	println(s)
}'
		expected_lines: [
			'Var in "global.main.main" "s" as (String): string',
		]
	},
	TraceFactsCase{
		name:           'script_string_var'
		code:           's := "world"
println(s)'
		expected_lines: [
			'Var in "global.main" "s" as (String): string',
		]
	},
]

fn test_trace_facts_pre_parse_cache() {
	w_bin := build_w_trace_facts()

	main_w := os.join_path(os.real_path(@VMODROOT), 'tests', 'cat', 'parallel_test_1',
		'main.w')
	assert os.is_file(main_w), 'test file not found: ${main_w}'

	res := os.execute('"${w_bin}" "${main_w}"')
	assert res.exit_code == 0, 'exit code ${res.exit_code}\n${res.output}'

	// Files discovered by parallel pre-parse must be served from cache,
	// never re-parsed by the comptime stage.
	must_be_cached := ['test_parallel', 'math', 'helper']
	mut errs := []string{}
	for alias in must_be_cached {
		cache_hit := 'using pre-parsed cached file for "${alias}"'
		fallback := 'importing "${alias}" from entry point'
		if !res.output.contains(cache_hit) {
			errs << '"${alias}": cache hit line not found'
		}
		if res.output.contains(fallback) {
			errs << '"${alias}": fallback import line found (should have been cached)'
		}
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		eprintln('full output:\n${res.output}')
		assert false, '${errs.len} pre-parse cache check(s) failed'
	}
	eprintln('[OK] pre-parse cache used for: ${must_be_cached}')
}

fn test_trace_facts_output() {
	w_bin := build_w_trace_facts()

	mut errs := []string{}
	for case in c_trace_facts_cases {
		res := os.execute('"${w_bin}" \'${case.code}\'')
		if res.exit_code != 0 {
			errs << '${case.name}: exit code ${res.exit_code}\n${res.output}'
			continue
		}

		mut missing := []string{}
		for expected in case.expected_lines {
			if !res.output.contains(expected) {
				missing << expected
			}
		}
		if missing.len > 0 {
			errs << '${case.name}: missing trace_facts lines:\n  ${missing.join('\n  ')}\n  in output:\n  ${res.output.trim_space()}'
			continue
		}

		eprintln('[OK] ${case.name}')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} trace_facts test(s) failed'
	}
}
