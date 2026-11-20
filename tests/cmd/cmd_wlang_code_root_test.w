// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.test.build

// `@code.root` should always resolve to the absolute directory of the "main" input file.

c_code_root_subdirs :: [3]string{
	'.',
	'a',
	'b/c',
}

c_code_root_prog :: 'fn main() { println(@code.root) }\n'

fn test_code_root_resolves_per_input_dir() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_code_root_test', allocator: a) or { panic(err.msg()) }

	// NOTE: PID to keep VM and C run separate
	base := os.join_path(os.w_tmp_dir(a), 'w_code_root_test_inputs_${os.getpid()}'@(a), a)
	os.rmdir_all(base, a) or {}
	os.mkdir_all(base, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(base, a) or {}
	}
	real_base := os.real_path(base, a)

	errs := []string{@allocator: a}
	seen_roots := []string{@allocator: a}
	for subdir in c_code_root_subdirs {
		dir := os.norm_path(os.join_path(base, subdir, a), a)
		os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
		prog := os.join_path(dir, 'prog.w', a)
		os.write_file(prog, c_code_root_prog, a) or { panic(err.msg()) }

		res := os.execute('"${w_bin}" -b vm run "${prog}"'@(a), a)
		if res.exit_code != 0 {
			errs << '${subdir}: exit code ${res.exit_code}\n${res.output}'@(a)
			continue
		}
		root := res.output.trim_space(a)
		seen_roots << root

		if !os.is_abs_path(root) {
			errs << '${subdir}: root "${root}" is not absolute'@(a)
			continue
		}

		want_rel := if subdir == '.' { '' } else { os.norm_path(subdir, a) }
		got_rel := root.trim_string_left(real_base, a).trim_left(os.c_path_separator, a)
		if got_rel != want_rel {
			errs << '${subdir}: expected base-relative root "${want_rel}", got "${got_rel}" (root "${root}")'@(a)
			continue
		}
		eprintln('[OK] @code.root for subdir "${subdir}" -> "${got_rel}"'@(a))
	}

	uniq := #[string]bool{@allocator: a}
	for r in seen_roots {
		uniq[r] = true
	}
	if uniq.len != seen_roots.len {
		errs << 'expected distinct roots per directory, got ${seen_roots}'@(a)
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} @code.root test(s) failed'
	}
}
