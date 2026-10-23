// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w.build
$import w.util.jobs

struct FlagCase {
	name      string
	flags     string // `wlang` flags, e.g. `-prod -b c`
	code      string // W program
	expected  string // expected output (checked if `exit_code` == 0)
	exit_code int
}

fn test_prod_flag() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_flag_test', allocator: a) or { panic(err.msg()) }

	prod_code := r'fn main() { $if @build.prod { println("prod") } $else { println("dev") } }'
	assert_code := r'fn main() { assert 1 == 2, "boom"; println("ok") }'
	side_code := r'fn side() bool { println("side"); return true }
fn main() { assert side(); println("ok") }'

	cases := []FlagCase{@allocator: a}
	cases << FlagCase{
		name:     'vm: @build.prod is false without -prod'
		code:     prod_code
		expected: 'dev\n'
	}
	cases << FlagCase{
		name:     'vm: @build.prod is true with -prod'
		flags:    '-prod'
		code:     prod_code
		expected: 'prod\n'
	}
	cases << FlagCase{
		name:     'c: @build.prod is false without -prod'
		flags:    '-b c'
		code:     prod_code
		expected: 'dev\n'
	}
	cases << FlagCase{
		name:     'c: @build.prod is true with -prod'
		flags:    '-prod -b c'
		code:     prod_code
		expected: 'prod\n'
	}
	cases << FlagCase{
		name:     'vm: @build.prod is a usable bool value'
		flags:    '-prod'
		code:     r'fn main() { println(@build.prod) }'
		expected: 'true\n'
	}
	cases << FlagCase{
		name:      'vm: a failing assert fires without -prod'
		code:      r'fn main() { assert 1 == 2, "boom" }'
		exit_code: 1
	}
	cases << FlagCase{
		name:     'vm: -prod removes the assert'
		flags:    '-prod'
		code:     assert_code
		expected: 'ok\n'
	}
	cases << FlagCase{
		name:     'c: -prod removes the assert'
		flags:    '-prod -b c'
		code:     assert_code
		expected: 'ok\n'
	}
	cases << FlagCase{
		name:     'vm: -prod removes also what assert calls'
		flags:    '-prod'
		code:     side_code
		expected: 'ok\n'
	}
	cases << FlagCase{
		name:     'c: -prod removes also what assert calls'
		flags:    '-prod -b c'
		code:     side_code
		expected: 'ok\n'
	}
	cases << FlagCase{
		name:     'vm: assert using import also removed'
		flags:    '-prod'
		code:     r'$import os
fn main() { assert os.getenv("W_UNSET_FOR_TEST") == "set"; println("ok") }'
		expected: 'ok\n'
	}
	cases << FlagCase{
		name:      'vm: unknown @build entry errors'
		code:      r'fn main() { println(@build.nope) }'
		exit_code: 1
	}

	cmds := []string{@allocator: a}
	for _, c in cases {
		cmds << '"${w_bin}" ${c.flags} -e \'${c.code}\''@(a)
	}
	results := jobs.execute(cmds, allocator: a)

	errs := []string{@allocator: a}
	for i, c in cases {
		res := results[i]
		if res.exit_code != c.exit_code {
			errs << '${c.name}: expected exit code ${c.exit_code}, got ${res.exit_code}\n${res.output}'@(a)
			continue
		}
		if c.exit_code == 0 && res.output != c.expected {
			errs << '${c.name}:\n  expected: ${c.expected.trim_space(a)}\n  actual:   ${res.output.trim_space(a)}'@(a)
			continue
		}
		eprintln('[OK] ${c.name}'@(a))
	}

	if errs.len > 0 {
		for _, e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} flag test(s) failed'
	}
}
