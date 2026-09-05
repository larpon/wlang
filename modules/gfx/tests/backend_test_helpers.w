$import mem
$import os
$import w.util.jobs

// NOTE: `$load`ed helper file for running *_test.w tests like `wtest` does but enables passing in
// compile time define flags for, for example, enabling a specific gfx backend...

c_gfx_suite_skipped_tests :: [
	// tests that build `wlang` themselves, also to run the gfx suite
	'backend_dx_test.w', 'backend_gl_test.w',
	'backend_vk_test.w', 'backend_webgpu_test.w',
	'window_x11_test.w', 'public_api_test.w',
]

fn run_gfx_suite(w_bin string, w_flags string, root string, a mem.Allocator) []string {
	gfx_dir := os.join_path(root, 'modules', 'gfx', a)
	files := []string{@allocator: a}
	for _, file in os.walk_ext(gfx_dir, '.w', allocator: a) {
		name := os.file_name(file, a)
		if name.ends_with('_test.w') && name !in c_gfx_suite_skipped_tests {
			files << file
		}
	}
	assert files.len > 0, 'no gfx tests found in ${gfx_dir}'
	cmds := []string{@allocator: a}
	for _, file in files {
		cmds << '"${w_bin}" -b c ${w_flags} run "${file}"'@(a)
	}
	results := jobs.execute(cmds, allocator: a)
	failures := []string{@allocator: a}
	for i, file in files {
		if results[i].exit_code != 0 {
			failures << '${os.file_name(file, a)} (exit ${results[i].exit_code}):\n${results[i].output}'@(a)
		}
	}
	return failures
}
