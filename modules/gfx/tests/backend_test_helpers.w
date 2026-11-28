$import mem
$import os
$import w.util.jobs

// NOTE: `$load`ed helper file for running *_test.w tests like `wtest` does but enables passing in
// compile time define flags for, for example, enabling a specific gfx backend...

c_gfx_suite_skipped_tests :: [
	// builds `wlang` + run the gfx suite
	'backend_dx_test.w', 'backend_gl_test.w',
	'backend_vk_test.w', 'backend_webgpu_test.w', 'backend_metal_test.w',
	'window_x11_test.w', 'window_virtual_test.w', 'public_api_test.w',
	// runs `wlang` on example with the default backend
	'compile_time_invaders_test.w',
	// runs `wlang -os android -d gfx_window=none` to transpile a program
	'android_window_none_test.w',
]

fn run_gfx_suite(w_bin string, w_flags string, root string, a mem.Allocator) []string {
	gfx_dir := os.join_path(root, 'modules', 'gfx', a)
	files := []string{@allocator: a}
	seen_skipped_files := []string{@allocator: a}
	for file in os.walk_ext(gfx_dir, '.w', allocator: a) {
		name := os.file_name(file, a)
		if name.ends_with('_test.w') {
			if name !in c_gfx_suite_skipped_tests {
				files << file
			} else {
				seen_skipped_files << name
			}
		}
	}
	assert files.len > 0, 'no gfx tests found in ${gfx_dir}'
	failures := []string{@allocator: a}
	for name in c_gfx_suite_skipped_tests {
		if name !in seen_skipped_files {
			failures << '${name} is in `c_gfx_suite_skipped_tests` but not encountered in ${gfx_dir} it should be removed from `c_gfx_suite_skipped_tests`'@(a)
		}
	}
	cmds := []string{@allocator: a}
	for file in files {
		cmds << '"${w_bin}" -b c ${w_flags} run "${file}"'@(a)
	}
	results :: jobs.execute(cmds, allocator: a)
	for i, file in files {
		if results[i].exit_code != 0 {
			failures << '${os.file_name(file, a)} (exit ${results[i].exit_code}):\n${results[i].output}'@(a)
		}
	}
	return failures
}
