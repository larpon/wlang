import os
import w.build

struct DebugCase {
	name           string
	code           string
	expected_lines []string // substrings that must appear in output
}

// NOTE: the trace prints a value as `<kind>:<value>`, since knowing the kind is most of the
// point of reading a VM trace.
const c_debug_cases = [
	DebugCase{
		name:           'bit_and'
		code:           'println(5 & 3)'
		expected_lines: ['.bit_and stack << int:1 (int:5 .bit_and int:3)']
	},
	DebugCase{
		name:           'bit_or'
		code:           'println(5 | 3)'
		expected_lines: ['.bit_or stack << int:7 (int:5 .bit_or int:3)']
	},
	DebugCase{
		name:           'bit_xor'
		code:           'println(5 ^ 3)'
		expected_lines: ['.bit_xor stack << int:6 (int:5 .bit_xor int:3)']
	},
	DebugCase{
		name:           'bit_not'
		code:           'println(~5)'
		expected_lines: ['.bit_not stack << int:-6 (~int:5)']
	},
	DebugCase{
		name:           'shl'
		code:           'println(1 << 5)'
		expected_lines: ['.shl stack << int:32 (int:1 .shl int:5)']
	},
	DebugCase{
		name:           'shr'
		code:           'println(16 >> 2)'
		expected_lines: ['.shr stack << int:4 (int:16 .shr int:2)']
	},
	DebugCase{
		name:           'mod'
		code:           'println(10 % 3)'
		expected_lines: ['.mod stack << int:1 (int:10 .mod int:3)']
	},
]

fn test_debug_execution_bitwise_output() {
	w_bin := build.w(name: 'w_debug_execution_test', vflags: ['-d', 'debug_execution']) or {
		panic(err)
	}

	mut errs := []string{}
	for case in c_debug_cases {
		res := os.execute('"${w_bin}" run \'${case.code}\'')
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
