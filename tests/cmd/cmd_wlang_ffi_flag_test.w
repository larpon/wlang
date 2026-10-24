// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.build
$import w.util.jobs

c_missing_flag_code :: "mylib :: \$system_library 'mylib'\nfn myfn() int \$foreign mylib 'real_myfn'\nfn main() {\n\tprintln(myfn())\n}\n"

struct FFIFlagCase {
	name         string
	file         string // W program file
	flags        string // `wlang` flags, e.g. `-b c`
	code         string // W program
	expect_fail  bool
	contains     string // text output must contain, if not empty
	not_contains string // text output must not contain, if not empty
}

fn test_ffi_flag_errors() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_ffi_flag_test', allocator: a) or { panic(err.msg()) }

	cases := []FFIFlagCase{@allocator: a}
	cases << FFIFlagCase{
		name:        'c: a missing `\$flag` for a used `\$foreign` library errors'
		file:        'w_ffi_missing_flag.w'
		flags:       '-b c'
		code:        c_missing_flag_code
		expect_fail: true
		contains:    '`mylib` is used but no C `\$flag` is set for it'
	}
	cases << FFIFlagCase{
		name:         'vm: a missing `\$flag` is a C target only error'
		file:         'w_ffi_missing_flag_vm.w'
		code:         c_missing_flag_code
		not_contains: 'no C `\$flag` is set for it'
	}
	cases << FFIFlagCase{
		name:        'vm: `\$flag` outside a `\$c` block errors'
		file:        'w_just_single_flag.w'
		code:        '\$flag .c-ld libm #flag -lm\nfn main() {\n\tprintln(1)\n}\n'
		expect_fail: true
		contains:    'only valid inside a `\$c <lib> { ... }` block'
	}
	cases << FFIFlagCase{
		name:        'vm: a bad entry in a `\$c` block errors'
		file:        'w_bad_c_block.w'
		code:        "libm :: \$system_library 'libm'\n\$c libm {\n\tgarbage\n}\nfn main() {\n\tprintln(1)\n}\n"
		expect_fail: true
		contains:    'unexpected entry in `\$c libm` block'
	}

	// NOTE: use PID to keep VM and C run separate
	dir := os.join_path(os.w_tmp_dir(a), 'w_ffi_flag_test_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	cmds := []string{@allocator: a}
	for _, c in cases {
		prog := os.join_path(dir, c.file, a)
		os.write_file(prog, c.code, a) or { panic(err.msg()) }
		cmds << '"${w_bin}" ${c.flags} run "${prog}"'@(a)
	}
	results := jobs.execute(cmds, allocator: a)

	errs := []string{@allocator: a}
	for i, c in cases {
		res := results[i]
		if c.expect_fail && res.exit_code == 0 {
			errs << '${c.name}: expected a non-zero exit code, got 0\n${res.output}'@(a)
			continue
		}
		if c.contains != '' && !res.output.contains(c.contains) {
			errs << '${c.name}: expected the output to contain "${c.contains}", got:\n${res.output}'@(a)
			continue
		}
		if c.not_contains != '' && res.output.contains(c.not_contains) {
			errs << '${c.name}: expected the output not to contain "${c.not_contains}", got:\n${res.output}'@(a)
			continue
		}
		eprintln('[OK] ${c.name}'@(a))
	}

	if errs.len > 0 {
		for _, e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} ffi flag test(s) failed'
	}
}
