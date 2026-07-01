import os
import w.build

// `@code.root` should always resolve to the absolute directory of the "main" input file.

const c_code_root_subdirs = [
	'.',
	'a',
	'b/c',
]

const c_code_root_prog = 'fn main() { println(@code.root) }\n'

fn test_code_root_resolves_per_input_dir() {
	w_bin := build.w(name: 'w_code_root_test') or { panic(err) }

	base := os.join_path(os.vtmp_dir(), 'w_code_root_test_inputs')
	os.rmdir_all(base) or {}
	os.mkdir_all(base) or { panic(err) }
	defer {
		os.rmdir_all(base) or {}
	}
	real_base := os.real_path(base)

	mut errs := []string{}
	mut seen_roots := []string{}
	for subdir in c_code_root_subdirs {
		dir := os.norm_path(os.join_path(base, subdir))
		os.mkdir_all(dir) or { panic(err) }
		prog := os.join_path(dir, 'prog.w')
		os.write_file(prog, c_code_root_prog) or { panic(err) }

		res := os.execute('"${w_bin}" run "${prog}"')
		if res.exit_code != 0 {
			errs << '${subdir}: exit code ${res.exit_code}\n${res.output}'
			continue
		}
		root := res.output.trim_space()
		seen_roots << root

		if !os.is_abs_path(root) {
			errs << '${subdir}: root "${root}" is not absolute'
			continue
		}

		want_rel := if subdir == '.' { '' } else { os.norm_path(subdir) }
		got_rel := root.trim_string_left(real_base).trim_left(os.path_separator)
		if got_rel != want_rel {
			errs << '${subdir}: expected base-relative root "${want_rel}", got "${got_rel}" (root "${root}")'
			continue
		}
		eprintln('[OK] @code.root for subdir "${subdir}" -> "${got_rel}"')
	}

	mut uniq := map[string]bool{}
	for r in seen_roots {
		uniq[r] = true
	}
	if uniq.len != seen_roots.len {
		errs << 'expected distinct roots per directory, got ${seen_roots}'
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} @code.root test(s) failed'
	}
}
