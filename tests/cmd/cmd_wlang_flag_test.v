// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import w.build
import w.util

fn build_w() string {
	return build.w(name: 'w_flag_test') or { panic(err) }
}

struct FlagCase {
	name      string
	flags     []string // `wlang` flags, e.g. ['--prod', '-b', 'c']
	code      string   // W program
	expected  string   // expected output (checked if `exit_code` == 0)
	exit_code int
}

const c_prod_cases = [
	FlagCase{
		name:     'vm: @build.prod is false without --prod'
		flags:    []
		code:     r'fn main() { $if @build.prod { println("prod") } $else { println("dev") } }'
		expected: 'dev\n'
	},
	FlagCase{
		name:     'vm: @build.prod is true with --prod'
		flags:    ['--prod']
		code:     r'fn main() { $if @build.prod { println("prod") } $else { println("dev") } }'
		expected: 'prod\n'
	},
	FlagCase{
		name:     'c: @build.prod is false without --prod'
		flags:    ['-b', 'c']
		code:     r'fn main() { $if @build.prod { println("prod") } $else { println("dev") } }'
		expected: 'dev\n'
	},
	FlagCase{
		name:     'c: @build.prod is true with --prod'
		flags:    ['--prod', '-b', 'c']
		code:     r'fn main() { $if @build.prod { println("prod") } $else { println("dev") } }'
		expected: 'prod\n'
	},
	FlagCase{
		name:     'vm: @build.prod is a usable bool value'
		flags:    ['--prod']
		code:     r'fn main() { println(@build.prod) }'
		expected: 'true\n'
	},
	FlagCase{
		name:      'vm: a failing assert fires without --prod'
		flags:     []
		code:      r'fn main() { assert 1 == 2, "boom" }'
		expected:  ''
		exit_code: 1
	},
	FlagCase{
		name:     'vm: --prod removes the assert'
		flags:    ['--prod']
		code:     r'fn main() { assert 1 == 2, "boom"; println("ok") }'
		expected: 'ok\n'
	},
	FlagCase{
		name:     'c: --prod removes the assert'
		flags:    ['--prod', '-b', 'c']
		code:     r'fn main() { assert 1 == 2, "boom"; println("ok") }'
		expected: 'ok\n'
	},
	FlagCase{
		name:     'vm: --prod removes what the assert alone calls'
		flags:    ['--prod']
		code:     r'fn side() bool { println("side"); return true }
fn main() { assert side(); println("ok") }'
		expected: 'ok\n'
	},
	FlagCase{
		name:     'c: --prod removes what the assert alone calls'
		flags:    ['--prod', '-b', 'c']
		code:     r'fn side() bool { println("side"); return true }
fn main() { assert side(); println("ok") }'
		expected: 'ok\n'
	},
	FlagCase{
		name:     'vm: an assert in an imported module is removed too'
		flags:    ['--prod']
		code:     r'$import os
fn main() { assert os.getenv("W_UNSET_FOR_TEST") == "set"; println("ok") }'
		expected: 'ok\n'
	},
	FlagCase{
		name:      'vm: an unknown @build constant errors'
		flags:     []
		code:      r'fn main() { println(@build.nope) }'
		expected:  ''
		exit_code: 1
	},
]

fn run_cases(cases []FlagCase) {
	w_bin := build_w()
	mut jobs := []util.ShellJob{cap: cases.len}
	for case in cases {
		mut args := ['"${w_bin}"']
		for f in case.flags {
			args << '"${f}"'
		}
		args << "-e '${case.code}'"
		jobs << util.ShellJob{
			cmd: args
		}
	}
	results := util.run_jobs(jobs, collect: true) or { panic(err.msg()) }

	mut errs := []string{}
	for i, job_res in results {
		case := cases[i]
		if job_res.result.exit_code != case.exit_code {
			errs << '${case.name}: expected exit code ${case.exit_code}, got ${job_res.result.exit_code}\n${job_res.result.output}'
			continue
		}
		if case.exit_code == 0 && job_res.result.output != case.expected {
			errs << '${case.name}:\n  expected: ${case.expected.trim_space()}\n  actual:   ${job_res.result.output.trim_space()}'
			continue
		}
		eprintln('[OK] ${case.name}')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} flag test(s) failed'
	}
}

fn test_prod_flag() {
	run_cases(c_prod_cases)
}
