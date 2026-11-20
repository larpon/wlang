// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w.test.build
$import w.util.jobs

c_missing_flag_code :: "mylib :: \$system_library 'mylib'\nfn myfn() int \$foreign mylib 'real_myfn'\nfn main() {\n\tprintln(myfn())\n}\n"

c_libc_block :: '\$c libc2 {\n\t#include <stdlib.h>\n\t\$flag .ld -lc\n}\n'
c_missing_header_block :: '\$c libc2 {\n\t#include <w_ffi_flag_test_missing.h>\n}\n'
c_missing_flag_contains :: '`libc2` is used but no C `\$flag` is set for it'

struct FFIFlagCase {
	name         string
	file         string // W program file
	flags        string // `wlang` flags, e.g. `-b c`
	code         string // W program
	expect_fail  bool
	contains     string // text output must contain, if not empty
	not_contains string // text output must not contain, if not empty
	load_file    string // file next to `file` for `$load`, if not empty
	load_code    string
}

// abs_program returns a program calling C `abs` of library `libc2` with `top` before and `in_main` at the start of `main`.
fn abs_program(top string, in_main string, a mem.Allocator) string {
	return "libc2 :: \$system_library 'libc'\n${top}fn c_abs(x int) int \$foreign libc2 'abs'\nfn main() {\n${in_main}\tprintln('abs: \${c_abs(-3)}')\n}\n"@(a)
}

// in_comptime_if returns `$if <cond> { <code> }` with `code` and `else_code` indented by one tab.
fn in_comptime_if(cond string, code string, else_code string, a mem.Allocator) string {
	out := '\$if ${cond} {\n${indent_lines(code, a)}}'@(a)
	if else_code != '' {
		out = '${out} \$else {\n${indent_lines(else_code, a)}}'@(a)
	}
	return '${out}\n'@(a)
}

// indent_lines returns `code` with all lines indented by one tab.
fn indent_lines(code string, a mem.Allocator) string {
	return '\t${code.trim_right('\n', a).replace('\n', '\n\t', a)}\n'@(a)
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
		flags:        '-b vm'
		code:         c_missing_flag_code
		not_contains: 'no C `\$flag` is set for it'
	}
	cases << FFIFlagCase{
		name:        'vm: `\$flag` outside a `\$c` block errors'
		file:        'w_just_single_flag.w'
		flags:       '-b vm'
		code:        '\$flag .c-ld libm #flag -lm\nfn main() {\n\tprintln(1)\n}\n'
		expect_fail: true
		contains:    'only valid inside a `\$c <lib> { ... }` block'
	}
	cases << FFIFlagCase{
		name:        'vm: a bad entry in a `\$c` block errors'
		file:        'w_bad_c_block.w'
		flags:       '-b vm'
		code:        "libm :: \$system_library 'libm'\n\$c libm {\n\tgarbage\n}\nfn main() {\n\tprintln(1)\n}\n"
		expect_fail: true
		contains:    'unexpected entry in `\$c libm` block'
	}

	undefined :: '@d.w_ffi_flag_test_undefined'
	defined :: '!@d.w_ffi_flag_test_undefined'
	cases << FFIFlagCase{
		name:        'c: a `\$c` block in removed `\$if` branch does not set `\$flag`'
		file:        'w_c_block_in_unselected_if.w'
		flags:       '-b c'
		code:        abs_program(in_comptime_if(undefined, c_libc_block, '', a), '', a)
		expect_fail: true
		contains:    c_missing_flag_contains
	}
	cases << FFIFlagCase{
		name:     'c: a `\$c` block in kept `\$if` branch set `\$flag`'
		file:     'w_c_block_in_selected_if.w'
		flags:    '-b c'
		code:     abs_program(in_comptime_if(defined, c_libc_block, '', a), '', a)
		contains: 'abs: 3'
	}
	cases << FFIFlagCase{
		name:     'c: only `\$c` block of kept `\$else` branch is emitted'
		file:     'w_c_block_in_else.w'
		flags:    '-b c'
		code:     abs_program(in_comptime_if(undefined, c_missing_header_block, c_libc_block, a), '', a)
		contains: 'abs: 3'
	}
	cases << FFIFlagCase{
		name:     'c: only the `\$c` blocks of selected nested `\$if` branches are emitted'
		file:     'w_c_block_in_nested_if.w'
		flags:    '-b c'
		code:     abs_program(in_comptime_if(defined, in_comptime_if(undefined, c_missing_header_block, c_libc_block, a), '', a), '', a)
		contains: 'abs: 3'
	}
	run_const :: 'has_libc :: \$run is_libc_wanted()\nfn is_libc_wanted() bool {\n\treturn true\n}\n'
	cases << FFIFlagCase{
		name:     'c: only the `\$c` block of a selected `\$if` on a `\$run` constant is emitted'
		file:     'w_c_block_in_run_const_if.w'
		flags:    '-b c'
		code:     abs_program('${run_const}${in_comptime_if('has_libc', c_libc_block, c_missing_header_block, a)}'@(a), '', a)
		contains: 'abs: 3'
	}
	cases << FFIFlagCase{
		name:      'c: a `\$c` block `\$load`ed in a kept `\$if` branch use `\$flag`'
		file:      'w_c_block_load_in_selected_if.w'
		flags:     '-b c'
		code:      abs_program(in_comptime_if(defined, "\$load 'w_c_block_loaded.w'\n", '', a), '', a)
		load_file: 'w_c_block_loaded.w'
		load_code: c_libc_block
		contains:  'abs: 3'
	}
	cases << FFIFlagCase{
		name:        'c: a `\$c` block `\$load`ed in kept `\$if` branch does not use `\$flag`'
		file:        'w_c_block_load_in_unselected_if.w'
		flags:       '-b c'
		code:        abs_program(in_comptime_if(undefined, "\$load 'w_c_block_loaded_2.w'\n", '', a), '', a)
		load_file:   'w_c_block_loaded_2.w'
		load_code:   c_libc_block
		expect_fail: true
		contains:    c_missing_flag_contains
	}
	cases << FFIFlagCase{
		name:     'c: only the `\$c` block of a selected fn body `\$if` branch is emitted'
		file:     'w_c_block_in_fn_body_if.w'
		flags:    '-b c'
		code:     abs_program('', indent_lines(in_comptime_if(undefined, c_missing_header_block, c_libc_block, a), a), a)
		contains: 'abs: 3'
	}
	cases << FFIFlagCase{
		name:        'c: a `\$c` block in a fn body `\$if` branch that is not selected sets no `\$flag`'
		file:        'w_c_block_in_unselected_fn_body_if.w'
		flags:       '-b c'
		code:        abs_program('', indent_lines(in_comptime_if(undefined, c_libc_block, '', a), a), a)
		expect_fail: true
		contains:    c_missing_flag_contains
	}

	guarded_block :: '\$c libc2 {\n\t#ifndef W_FFI_FLAG_TEST_SEEN\n\t#define W_FFI_FLAG_TEST_SEEN\n\t#else\n\t#error the block is added twice\n\t#endif\n\t#include <stdlib.h>\n\t\$flag .ld -lc\n}\n'
	poly_fn :: 'fn same(x \$T) \$T {\n${indent_lines(guarded_block, a)}\treturn x\n}\n'@(a)
	cases << FFIFlagCase{
		name:     'c: a `\$c` block in a `\$T` fn with two instances is emitted once'
		file:     'w_c_block_in_poly_fn.w'
		flags:    '-b c'
		code:     abs_program(poly_fn, '\tprintln(same(1))\n\tprintln(same(2.5))\n', a)
		contains: 'abs: 3'
	}

	// NOTE: use PID to keep VM and C run separate
	dir := os.join_path(os.w_tmp_dir(a), 'w_ffi_flag_test_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	cmds := []string{@allocator: a}
	for c in cases {
		prog := os.join_path(dir, c.file, a)
		os.write_file(prog, c.code, a) or { panic(err.msg()) }
		if c.load_file != '' {
			os.write_file(os.join_path(dir, c.load_file, a), c.load_code, a) or { panic(err.msg()) }
		}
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
		for e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} ffi flag test(s) failed'
	}
}
