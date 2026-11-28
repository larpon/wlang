$import mem
$import os
$import w.test.build
$import w.util.jobs

c_print_public_api :: '\$import gfx\nfor line in gfx.public_api(context.temp_allocator) { println(line) }'

fn api_difference(api []string, reference []string, prefix string, a mem.Allocator) string {
	difference := ''
	for line in api {
		if line !in reference {
			difference = '${difference}\n  ${prefix} ${line}'@(a)
		}
	}
	return difference
}

fn test_all_backends_have_same_public_api() {
	a := context.temp_allocator
	w_bin :: build.w(name: 'w_for_gfx_api_test', allocator: a) or { panic(err.msg()) }
	variants :: [
		'',
		'-d gfx_backend=gl',
		'-d gfx_backend=vulkan',
		'-d gfx_backend=webgpu',
		'-cc cc -d gfx_backend=dx',
		'-d gfx_window=x11',
		'-d gfx_window=none',
		'-d gfx_window=virtual',
	]
	cmds := []string{@allocator: a}
	for flags in variants {
		cmds << '"${w_bin}" -b c ${flags} -e \'${c_print_public_api}\''@(a)
	}
	results :: jobs.execute(cmds, allocator: a)
	for i, result in results {
		assert result.exit_code == 0, '`${variants[i]}` failed (exit ${result.exit_code}):\n${result.output}'
	}
	reference := results[0].output.trim_space(a).split_into_lines(a)
	assert reference.len > 0
	failures := ''
	for i := 1; i < variants.len; i++ {
		api := results[i].output.trim_space(a).split_into_lines(a)
		difference :: '${api_difference(reference, api, '-', a)}${api_difference(api, reference, '+', a)}'@(a)
		if difference != '' {
			failures = '${failures}\n`${variants[i]}` differs from the default build:${difference}'@(a)
		}
	}
	assert failures == '', failures
}

fn test_browser_has_same_public_api() {
	a := context.temp_allocator
	emcc :: os.find_abs_path_of_executable('emcc', a) or {
		assert false, '`emcc` of Emscripten is not in PATH'
		return
	}
	node :: os.find_abs_path_of_executable('node', a) or {
		assert false, '`node` is not in PATH'
		return
	}
	w_bin :: build.w(name: 'w_for_gfx_api_test', allocator: a) or { panic(err.msg()) }
	dir :: os.join_path(os.w_tmp_dir(a), 'w_gfx_browser_api_${os.getpid()}'@(a), a)
	os.mkdir_all(dir) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	src :: os.join_path(dir, 'api.w', a)
	os.write_file(src, c_print_public_api, a) or { panic(err.msg()) }
	js :: os.join_path(dir, 'api.js', a)
	build_res := os.execute('"${w_bin}" -os wasm32_emcc -cc "${emcc}" -o "${js}" "${src}"'@(a), a)
	assert build_res.exit_code == 0, 'browser build failed:\n${build_res.output}'
	browser := os.execute('"${node}" "${js}"'@(a), a)
	assert browser.exit_code == 0, 'browser api run failed:\n${browser.output}'
	desktop := os.execute('"${w_bin}" -b c -e \'${c_print_public_api}\''@(a), a)
	assert desktop.exit_code == 0, 'desktop api run failed:\n${desktop.output}'
	reference := desktop.output.trim_space(a).split_into_lines(a)
	api := browser.output.trim_space(a).split_into_lines(a)
	difference :: '${api_difference(reference, api, '-', a)}${api_difference(api, reference, '+', a)}'@(a)
	assert difference == '', '`-os wasm32_emcc` differs from the default build:${difference}'
}
