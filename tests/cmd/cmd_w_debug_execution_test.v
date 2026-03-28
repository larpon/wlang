import os
import vxt

const c_cmd_root_path = os.join_path(os.real_path(@VMODROOT), 'cmd')

fn build_w_debug() string {
	v_exe := vxt.vexe()
	assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'

	w_source := os.join_path(c_cmd_root_path, 'w.v')
	w_bin := os.join_path(os.vtmp_dir(), 'w_debug_execution_test')
	build_res := os.execute('${v_exe} -d debug_execution "${w_source}" -o "${w_bin}"')
	assert build_res.exit_code == 0, 'failed to build w with -d debug_execution:\n${build_res.output}'
	assert os.is_executable(w_bin), 'w binary not found at ${w_bin}'

	return w_bin
}

struct DebugCase {
	name           string
	code           string
	expected_lines []string // substrings that must appear in output
}

const c_debug_cases = [
	DebugCase{
		name:           'bit_and'
		code:           'println(5 & 3)'
		expected_lines: ['.bit_and stack << 1 (5 .bit_and 3)']
	},
	DebugCase{
		name:           'bit_or'
		code:           'println(5 | 3)'
		expected_lines: ['.bit_or stack << 7 (5 .bit_or 3)']
	},
	DebugCase{
		name:           'bit_xor'
		code:           'println(5 ^ 3)'
		expected_lines: ['.bit_xor stack << 6 (5 .bit_xor 3)']
	},
	DebugCase{
		name:           'bit_not'
		code:           'println(~5)'
		expected_lines: ['.bit_not stack << -6 (~5)']
	},
	DebugCase{
		name:           'shl'
		code:           'println(1 << 5)'
		expected_lines: ['.shl stack << 32 (1 .shl 5)']
	},
	DebugCase{
		name:           'shr'
		code:           'println(16 >> 2)'
		expected_lines: ['.shr stack << 4 (16 .shr 2)']
	},
	DebugCase{
		name:           'mod'
		code:           'println(10 % 3)'
		expected_lines: ['.mod stack << 1 (10 .mod 3)']
	},
]

fn test_debug_execution_bitwise_output() {
	w_bin := build_w_debug()

	mut errs := []string{}
	for case in c_debug_cases {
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
			errs << '${case.name}: missing debug lines:\n  ${missing.join('\n  ')}\n  in output:\n  ${res.output.trim_space()}'
			continue
		}

		eprintln('[OK] ${case.name}')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} debug_execution test(s) failed'
	}
}
