$import mem
$import os
$import w.build.android
$import w.cc

fn test_fetch_env_override() {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'native_test_fetch', a)
	os.mkdir_all(dir, allocator: a)!
	os.setenv('W_NATIVE_TEST_HOME', '${dir}/', true)
	// override is used as-is and nothing is downloaded
	root := android.fetch(
		name:         'x'
		version:      '1.0.0'
		url:          'https://example.invalid/x-1.0.0.zip'
		sha256:       '00'
		env_override: 'W_NATIVE_TEST_HOME'
		allocator:    a
	)!
	assert root == dir
	os.setenv('W_NATIVE_TEST_HOME', os.join_path_single(dir, 'missing', a), true)
	missing := android.fetch(url: 'https://example.invalid/x.zip', env_override: 'W_NATIVE_TEST_HOME', allocator: a) or {
		'error'
	}
	assert missing == 'error'
	os.unsetenv('W_NATIVE_TEST_HOME')
	os.rmdir_all(dir, a) or {}
}

fn test_build_library_follows_headers() ! {
	// Tests building a static library *twice* with a host C compiler.
	// The header is changed the second time whihc should result in object being compiled and library archived again at the same path
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_native_headers_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	os.mkdir_all(dir, allocator: a)!
	clang := os.find_abs_path_of_executable('clang', a) or { panic('`clang` not found, install clang') }
	ar := os.find_abs_path_of_executable('ar', a) or { panic('`ar` not found, install binutils') }
	src := os.join_path_single(dir, 'v.c', a)
	os.write_file(src, '#include "v.h"\nint v(void) { return V; }\n', a)!
	main_src := os.join_path_single(dir, 'main.c', a)
	os.write_file(main_src, 'int v(void);\nint main(void) { return v(); }\n', a)!
	req := android.NativeRequest{
		arch:      'x86_64'
		w_arch:    'amd64'
		toolchain: cc.Toolchain{
			cc:   clang
			cxx:  clang
			ar:   ar
			kind: .clang
		}
	}
	lib := android.Library{
		name:     'v'
		kind:     .static
		sources:  [android.Source{path: src, lang: .c}]
		includes: [dir]
	}
	for value in [3, 5] {
		os.write_file(os.join_path_single(dir, 'v.h', a), '#define V ${value}\n'@(a), a)!
		built := android.build_library(&req, &lib, os.join_path_single(dir, 'cache', a), a)!
		exe := os.join_path_single(dir, 'main', a)
		res := os.execute('${clang} -o "${exe}" "${main_src}" "${built.path}"'@(a), a)
		assert res.exit_code == 0, res.output
		assert os.execute(os.quoted_path(exe, a), a).exit_code == value
	}
}
