// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c
}

$import os
$import w.exe

fn test_shared_library_inits_globals_once_and_runs_main() {
	$if @os.windows {
		return
	}
	a := context.temp_allocator
	w_bin :: exe.w(allocator: a) or {
		assert false, 'failed to find the W executable: ${err.msg()}'
		return
	}
	os.find_abs_path_of_executable('cc', a) or {
		eprintln('[${@code.fn}] no `cc` found, skipped')
		return
	}

	// library written in W containing a *runtime* initialized global and `main` started from `__w_main`
	lib_w_source :: 'values := [1, 2, 3]

fn w_main(argc int, argv &&char) int \$foreign libc \'__w_main\'

@[export: \'lib_push\']
fn push(x int) int {
	values << x
	return int(values.len)
}

@[export: \'lib_start\']
fn start() int {
	return w_main(0, nil)
}

fn main() {
	values << 100
	println(\'main \${values.len}\')
}
'

	// C host program loading the shared W library (calling exports)
	host_source :: '#include <dlfcn.h>
#include <stdio.h>
int main(int argc, char** argv) {
	void* lib = dlopen(argv[1], RTLD_NOW);
	if (!lib) { printf("dlopen failed: %s\\n", dlerror()); return 1; }
	int (*push)(int) = (int (*)(int))dlsym(lib, "lib_push");
	int (*start)(void) = (int (*)(void))dlsym(lib, "lib_start");
	printf("push %d\\n", push(4));
	printf("push %d\\n", push(5));
	fflush(stdout);
	printf("start %d\\n", start());
	printf("push %d\\n", push(6));
	return 0;
}
'
	dir := os.join_path(os.w_tmp_dir(a), 'w_shared_library_${os.getpid()}'@(a), a)
	os.mkdir_all(dir) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	lib_w := os.join_path(dir, 'lib.w', a)
	lib_so := os.join_path(dir, 'libw_shared.so', a)
	host_c := os.join_path(dir, 'host.c', a)
	host := os.join_path(dir, 'host', a)
	os.write_file(lib_w, lib_w_source, a) or { panic(err.msg()) }
	os.write_file(host_c, host_source, a) or { panic(err.msg()) }

	lib_res :: os.execute('"${w_bin}" -shared -o "${lib_so}" "${lib_w}"'@(a), a)
	assert lib_res.exit_code == 0, 'building the library failed:\n${lib_res.output}'
	host_res :: os.execute('cc -o "${host}" "${host_c}" -ldl'@(a), a)
	assert host_res.exit_code == 0, 'building the C host failed:\n${host_res.output}'

	res :: os.execute('"${host}" "${lib_so}"'@(a), a)
	assert res.exit_code == 0, 'C host failed:\n${res.output}'
	assert res.output == 'push 4\npush 5\nmain 6\nstart 0\npush 7\n', 'unexpected output:\n${res.output}'
}

fn test_shared_flag_rejects_run() {
	a := context.temp_allocator
	w_bin :: exe.w(allocator: a) or {
		assert false, 'failed to find the W executable: ${err.msg()}'
		return
	}
	res :: os.execute('"${w_bin}" -shared -b c run \'fn main() {}\''@(a), a)
	assert res.exit_code != 0
	assert res.output.contains('-shared only builds'), 'unexpected output:\n${res.output}'
}
