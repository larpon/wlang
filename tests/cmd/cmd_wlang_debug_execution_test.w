$import os
$import w.test.build

struct DebugCase {
	name           string
	code           string
	expected_lines []string // substrings that must appear in output
}

// NOTE: the trace prints a value as `<kind>:<value>`, since knowing the kind is most of the
// point of reading a VM trace.
c_debug_cases :: [8]DebugCase{
	DebugCase{name: 'bit_and', code: 'println(5 & 3)', expected_lines: ['.bit_and stack << int:1 (int:5 .bit_and int:3)']},
	DebugCase{name: 'bit_or', code: 'println(5 | 3)', expected_lines: ['.bit_or stack << int:7 (int:5 .bit_or int:3)']},
	DebugCase{name: 'bit_xor', code: 'println(5 ^ 3)', expected_lines: ['.bit_xor stack << int:6 (int:5 .bit_xor int:3)']},
	DebugCase{name: 'bit_not', code: 'println(~5)', expected_lines: ['.bit_not stack << int:-6 (~int:5)']},
	DebugCase{name: 'shl', code: 'println(1 << 5)', expected_lines: ['.shl stack << int:32 (int:1 .shl int:5)']},
	DebugCase{name: 'shr', code: 'println(16 >> 2)', expected_lines: ['.shr stack << int:4 (int:16 .shr int:2)']},
	DebugCase{name: 'mod', code: 'println(10 % 3)', expected_lines: ['.mod stack << int:1 (int:10 .mod int:3)']},
	DebugCase{name: 'bit_and_shl_bit_or', code: 'println((5 & 3) | 8 << 1)', expected_lines: ['.bit_and stack << int:1 (int:5 .bit_and int:3)', '.shl stack << int:16 (int:8 .shl int:1)', '.bit_or stack << int:17 (int:1 .bit_or int:16)']},
}

fn test_debug_execution_bitwise_output() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_debug_execution_test', wflags: ['-d', 'debug_execution'], allocator: a) or {
		panic(err.msg())
	}

	errs := []string{@allocator: a}
	for case in c_debug_cases {
		res := os.execute('"${w_bin}" -b vm run \'${case.code}\''@(a), a)
		if res.exit_code != 0 {
			errs << '${case.name}: exit code ${res.exit_code}\n${res.output}'@(a)
			continue
		}

		missing := []string{@allocator: a}
		for expected in case.expected_lines {
			if !res.output.contains(expected) {
				missing << expected
			}
		}
		if missing.len > 0 {
			errs << '${case.name}: missing debug lines:\n  ${missing.join('\n  ', a)}\n  in output:\n  ${res.output.trim_space(a)}'@(a)
			continue
		}

		eprintln('[OK] ${case.name}'@(a))
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} debug_execution test(s) failed'
	}
}
