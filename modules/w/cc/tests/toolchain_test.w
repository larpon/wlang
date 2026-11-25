$test {
	backends: c
	os: nix
}
$import mem
$import os
$import w.cc

fn test_c_jobs_build_and_cache() ! {
	a := mem.default_allocator()
	work_dir := os.join_path_single(os.w_tmp_dir(a), 'w_build_compile_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(work_dir, a) or {}
	}
	toolchain := cc.host_toolchain('', .prod, '', a)!
	// unique source should not cache build
	c_build := cc.CBuild{
		toolchain:   toolchain
		arch:        'host'
		program:     ['int main(void) { return ${os.getpid() % 100 + 3}; }\n'@(a)]
		output_name: 'w_compile_test'
		work_dir:    os.join_path_single(work_dir, 'first', a)
		cache_dir:   os.join_path_single(work_dir, 'cache', a)
	}
	jobs := cc.c_jobs(&c_build, a)!
	assert jobs.compiles.len == 1
	assert jobs.link.args.len > 0
	cc.run_c_jobs([jobs])!
	res := os.execute(os.quoted_path(jobs.output, a), a)
	assert res.exit_code == os.getpid() % 100 + 3
	// a `wlang` build writes C file to a new work dir each time
	os.rmdir_all(c_build.work_dir, a)!
	c_build.work_dir = os.join_path_single(work_dir, 'next', a)
	cached := cc.c_jobs(&c_build, a)!
	assert cached.compiles.len == 0
	assert cached.link.args.len == 0
	assert cached.output == jobs.output
}

fn test_c_jobs_without_cache_is_one_command() ! {
	a := mem.default_allocator()
	work_dir := os.join_path_single(os.w_tmp_dir(a), 'w_build_compile_one_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(work_dir, a) or {}
	}
	c_build := cc.CBuild{
		toolchain:   cc.host_toolchain('', .any, '', a)!
		program:     ['int main(void) { return 7; }\n']
		output_name: 'w_compile_one'
		work_dir:    work_dir
	}
	jobs := cc.c_jobs(&c_build, a)!
	assert jobs.compiles.len == 1
	assert jobs.link.args.len == 0
	cc.run_c_jobs([jobs])!
	assert os.execute(os.quoted_path(jobs.output, a), a).exit_code == 7
}

fn test_parse_flags() {
	a := mem.default_allocator()
	f := cc.parse_flags(['-I/x/include /x/lib.c -DX=1 -pthread', '-I /y -D Y -DX=1'], [
		'-L/l -lm -lc -framework CoreAudio',
		'-lm',
		'-l z',
	], a)
	assert f.include_dirs == ['/x/include', '/y']
	assert f.defines == ['X=1', 'Y']
	assert f.sources == ['/x/lib.c']
	assert f.cflags == ['-pthread']
	assert f.lib_dirs == ['/l']
	assert f.libs == ['m', 'c', 'z']
	assert f.ldflags == ['-framework', 'CoreAudio']
	g := cc.parse_flags(['-lm -isystem /a -isystem /b -isystem /a'], []string{}, a)
	assert g.libs == ['m']
	assert g.cflags == ['-isystem', '/a', '-isystem', '/b', '-isystem', '/a']
	assert g.compile_args(a) == ['-isystem', '/a', '-isystem', '/b', '-isystem', '/a']
	assert g.link_args(['m'], a) == []string{}
}

fn user_flags(cflags string, ldflags string, a mem.Allocator) cc.Flags {
	f := cc.make_flags(a)
	f.add_text(cflags, .compile, a)
	f.add_text(ldflags, .link, a)
	return f
}

fn test_user_flags_keep_their_order() {
	a := mem.default_allocator()
	custom := user_flags('--target=aarch64-linux-gnu -mcpu=cortex-a53 /O2 -Xclang -fcolor-diagnostics', '', a)
	assert custom.compile_args(a) == ['--target=aarch64-linux-gnu', '-mcpu=cortex-a53', '/O2', '-Xclang', '-fcolor-diagnostics']
	whole := user_flags('', '-Wl,--whole-archive -lfoo -Wl,--no-whole-archive', a)
	assert whole.link_args([]string{}, a) == ['-Wl,--whole-archive', '-lfoo', '-Wl,--no-whole-archive']
	groups := user_flags('', '-Wl,-Bstatic -lssl -Wl,-Bdynamic -lz', a)
	assert groups.link_args([]string{}, a) == ['-Wl,-Bstatic', '-lssl', '-Wl,-Bdynamic', '-lz']
	repeated := user_flags('', '-la -lb -la -Xlinker -lc -L/x', a)
	assert repeated.link_args(['c'], a) == ['-la', '-lb', '-la', '-Xlinker', '-lc', '-L/x']
	files := user_flags('-include config.c -MF deps.c /x/lib.c -I /y', '', a)
	assert files.sources == ['/x/lib.c']
	assert files.compile_args(a) == ['-include', 'config.c', '-MF', 'deps.c', '-I', '/y']
}

fn test_program_build_flags() {
	a := mem.default_allocator()
	p := cc.Program{
		source:    'int main(void) { return 0; }'
		flags:     cc.parse_flags(['-I/x/include /x/lib.c', '-DX=1'], ['-lm -lc', '-lm'], a)
		backtrace: true
	}
	tc := cc.Toolchain{
		cc:           'gcc'
		kind:         .gcc
		target_os:    'windows'
		builtin_libs: ['c']
		prod_cflags:  ['-O3']
	}
	b := cc.program_build(p, &tc,
		kind:      .shared
		prod:      true
		lib_name:  'x.dll'
		flags:     user_flags('-DX=1 -DU', '-lws2_32', a)
		allocator: a
	)
	assert b.sources == ['/x/lib.c']
	assert b.cflags == ['-std=gnu11', '-O3', '-DNDEBUG', '-fPIC', '-I/x/include', '-DX=1', '-DX=1', '-DU']
	assert b.link_flags == ['-O3', '-Wl,--no-insert-timestamp', '-rdynamic', '-shared', '-lws2_32', '-lm']
}

fn test_program_build_drops_host_includes_of_cross_toolchains() {
	a := mem.default_allocator()
	p := cc.Program{
		source: 'int x;'
		flags:  cc.parse_flags(['-I/usr/include/SDL2 -I./include'], ['-lpthread -lm'], a)
	}
	tc := cc.Toolchain{
		cc:           'clang'
		kind:         .clang
		sysroot:      '/ndk/sysroot'
		target_os:    'android'
		builtin_libs: ['pthread']
	}
	b := cc.program_build(p, &tc, flags: user_flags('-I/usr/include/extra', '', a), allocator: a)
	assert b.cflags == ['-I./include', '-I/usr/include/extra']
	assert b.link_flags == ['-lm']
	assert cc.is_host_include_dir('/usr/include/SDL2')
	assert !cc.is_host_include_dir('./include')
}

fn test_c_jobs_cache_follows_headers_and_libraries() ! {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_cgen_cache_deps_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	os.mkdir_all(os.join_path_single(dir, 'inc', a), allocator: a)!
	header := os.join_path(dir, 'inc', 'v.h', a)
	lib_src := os.join_path_single(dir, 'lib.c', a)
	lib := os.join_path_single(dir, 'lib.o', a)
	tc := cc.host_toolchain('', .prod, '', a)!
	b := cc.CBuild{
		toolchain:   tc
		arch:        'host'
		program:     ['#include "v.h"\nint lib(void);\nint main(void) { return V + lib(); }\n']
		cflags:      ['-I${os.join_path_single(dir, 'inc', a)}'@(a)]
		objects:     [lib]
		output_name: 'w_cache_deps'
		work_dir:    os.join_path_single(dir, 'work', a)
		cache_dir:   os.join_path_single(dir, 'cache', a)
	}
	for i, values in [[3, 10], [5, 10], [5, 20]] {
		os.write_file(header, '#define V ${values[0]}\n'@(a), a)!
		os.write_file(lib_src, 'int lib(void) { return ${values[1]}; }\n'@(a), a)!
		assert os.execute('cc -c -o "${lib}" "${lib_src}"'@(a), a).exit_code == 0
		jobs := cc.c_jobs(&b, a)!
		assert jobs.compiles.len == if i == 2 { 0 } else { 1 }, '${i}'
		cc.run_c_jobs([jobs])!
		assert os.execute(os.quoted_path(jobs.output, a), a).exit_code == values[0] + values[1]
	}
	cached := cc.c_jobs(&b, a)!
	assert cached.compiles.len == 0 && cached.link.args.len == 0
}

fn test_c_jobs_links_with_the_cflags() ! {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_cgen_link_cflags_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	for cache_dir in ['', os.join_path_single(dir, 'cache', a)] {
		b := cc.CBuild{
			toolchain:   cc.host_toolchain('', .prod, '', a)!
			arch:        'host'
			program:     [
				'#include <math.h>\nvolatile double x = 2.0;\nint main(void) { return (int)sqrt(x * 8.0); }\n',
				'int y;\n',
			]
			cflags:      ['-lm']
			output_name: 'w_link_cflags'
			work_dir:    os.join_path_single(dir, 'work', a)
			cache_dir:   cache_dir
		}
		jobs := cc.c_jobs(&b, a)!
		assert '-lm' in jobs.link.args
		cc.run_c_jobs([jobs])!
		assert os.execute(os.quoted_path(jobs.output, a), a).exit_code == 4
	}
}

fn test_c_jobs_compiles_again_after_a_failed_run() ! {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_cgen_failed_run_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	os.mkdir_all(dir, allocator: a)!
	header := os.join_path_single(dir, 'v.h', a)
	bad_src := os.join_path_single(dir, 'bad.c', a)
	b := cc.CBuild{
		toolchain:   cc.host_toolchain('', .prod, '', a)!
		arch:        'host'
		program:     ['#include "v.h"\nint main(void) { return V; }\n']
		sources:     [bad_src]
		cflags:      ['-I${dir}'@(a)]
		output_name: 'w_failed_run'
		work_dir:    os.join_path_single(dir, 'work', a)
		cache_dir:   os.join_path_single(dir, 'cache', a)
	}
	os.write_file(header, '#define V 3\n', a)!
	os.write_file(bad_src, 'int z;\n', a)!
	cc.run_c_jobs([cc.c_jobs(&b, a)!])!
	os.write_file(header, '#define V 4\n', a)!
	os.write_file(bad_src, 'int z = ;\n', a)!
	jobs := cc.c_jobs(&b, a)!
	assert jobs.compiles.len == 2
	cc.run_c_jobs([jobs], parallel: false) or {}
	os.write_file(header, '#define V 3\n', a)!
	os.write_file(bad_src, 'int z;\n', a)!
	b.link_flags = ['-lm']
	last := cc.c_jobs(&b, a)!
	cc.run_c_jobs([last])!
	assert os.execute(os.quoted_path(last.output, a), a).exit_code == 3
}

fn test_c_jobs_with_an_unknown_compiler() ! {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_cc_unknown_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	os.mkdir_all(dir, allocator: a)!
	host_cc := cc.cc_command('', .prod, a)!
	wrapper := os.join_path_single(dir, 'w_unknown_cc', a)
	os.write_file(wrapper, '#!/bin/sh\nfor arg in "\$@"; do\n\tif [ "\$arg" = --version ]; then\n\t\texit 1\n\tfi\ndone\nexec ${os.quoted_path(host_cc[0], a)} "\$@"\n'@(a), a)!
	os.chmod(wrapper, 0o755)!
	toolchain := cc.host_toolchain(wrapper, .prod, '', a)!
	assert toolchain.kind == .unknown
	assert toolchain.prod_cflags == ['-O2']
	for cache_dir in ['', os.join_path_single(dir, 'cache', a)] {
		b := cc.CBuild{
			toolchain:   toolchain
			arch:        'host'
			program:     ['int main(void) { return 5; }\n']
			output_name: 'w_unknown_cc_out'
			work_dir:    os.join_path_single(dir, 'work', a)
			cache_dir:   cache_dir
		}
		jobs := cc.c_jobs(&b, a)!
		cc.run_c_jobs([jobs])!
		assert os.execute(os.quoted_path(jobs.output, a), a).exit_code == 5
		if cache_dir != '' {
			assert '-MMD' !in jobs.compiles[0].args
			again := cc.c_jobs(&b, a)!
			assert again.compiles.len == 1
			cc.run_c_jobs([again])!
			assert os.execute(os.quoted_path(again.output, a), a).exit_code == 5
		}
	}
}
