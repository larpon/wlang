// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w.test.build

fn work_dir(a mem.Allocator) string {
	// NOTE: PID to keep VM and C run separate
	return os.join_path(os.w_tmp_dir(a), 'w_o_flag_test_${os.getpid()}'@(a), a)
}

fn testsuite_begin() {
	os.mkdir_all(work_dir(context.temp_allocator), allocator: context.temp_allocator) or { panic(err.msg()) }
}

fn testsuite_end() {
	os.rmdir_all(work_dir(context.temp_allocator), context.temp_allocator) or {}
}

fn write_prog(name string, a mem.Allocator) string {
	prog := os.join_path(work_dir(a), name, a)
	os.write_file(prog, 'fn main() {\n\tprintln("hi from -o")\n}\n', a) or { panic(err.msg()) }
	return prog
}

fn test_o_c_source_implies_c_backend() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_o_flag_test', allocator: a) or { panic(err.msg()) }
	prog := write_prog('c_src.w', a)
	out := os.join_path(work_dir(a), 'c_src.c', a)

	res := os.execute('"${w_bin}" -o "${out}" "${prog}"'@(a), a)
	assert res.exit_code == 0, 'expected success for -o ${out}, got:\n${res.output}'
	assert os.is_file(out, a), 'expected C source at ${out}'
	source := os.read_file(out, a) or { panic(err.msg()) }
	assert source.contains('#include'), 'expected C source, got:\n${source}'

	res_run := os.execute('"${w_bin}" -b vm -o "${out}" run "${prog}"'@(a), a)
	assert res_run.exit_code != 0, 'expected failure for -o *.c together with run'
}

fn test_o_c_backend_executable() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_o_flag_test', allocator: a) or { panic(err.msg()) }
	prog := write_prog('exe.w', a)
	out := os.join_path(work_dir(a), 'exe', a)

	res := os.execute('"${w_bin}" -b c -o "${out}" "${prog}"'@(a), a)
	assert res.exit_code == 0, 'expected success for -b c -o ${out}, got:\n${res.output}'
	assert os.is_executable(out, a), 'expected executable at ${out}'
	exe_res := os.execute('"${out}"'@(a), a)
	assert exe_res.exit_code == 0, 'built executable failed:\n${exe_res.output}'
	assert exe_res.output.contains('hi from -o'), 'unexpected output:\n${exe_res.output}'

	out_run := os.join_path(work_dir(a), 'exe_run', a)
	res_run := os.execute('"${w_bin}" -b c -o "${out_run}" run "${prog}"'@(a), a)
	assert res_run.exit_code == 0, 'expected success, got:\n${res_run.output}'
	assert res_run.output.contains('hi from -o'), 'unexpected output:\n${res_run.output}'
	assert os.is_executable(out_run, a), 'expected executable to be kept at ${out_run}'
}

fn test_o_vm_backend_bytecode() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_o_flag_test', allocator: a) or { panic(err.msg()) }
	prog := write_prog('bc.w', a)

	out_bare := os.join_path(work_dir(a), 'bc_bare', a)
	res_bare := os.execute('"${w_bin}" -o "${out_bare}" "${prog}"'@(a), a)
	assert res_bare.exit_code == 0, 'expected success, got:\n${res_bare.output}'
	assert os.is_executable(out_bare, a), 'expected an executable at ${out_bare}'
	bare_res := os.execute('"${out_bare}"'@(a), a)
	assert bare_res.output.contains('hi from -o'), 'unexpected output:\n${bare_res.output}'

	out_wbc := os.join_path(work_dir(a), 'bc_explicit.wbc', a)
	res_wbc := os.execute('"${w_bin}" -o "${out_wbc}" "${prog}"'@(a), a)
	assert res_wbc.exit_code == 0, 'expected success, got:\n${res_wbc.output}'
	assert os.is_file(out_wbc, a), 'expected bytecode at ${out_wbc}'
	load_res := os.execute('"${w_bin}" -load-bc "${out_wbc}"'@(a), a)
	assert load_res.exit_code == 0, 'load-bc failed:\n${load_res.output}'
	assert load_res.output.contains('hi from -o'), 'unexpected output:\n${load_res.output}'

	out_run := os.join_path(work_dir(a), 'bc_run.wbc', a)
	res_run := os.execute('"${w_bin}" -b vm -o "${out_run}" run "${prog}"'@(a), a)
	assert res_run.exit_code == 0, 'expected success, got:\n${res_run.output}'
	assert res_run.output.contains('hi from -o'), 'unexpected output:\n${res_run.output}'
	assert os.is_file(out_run, a), 'expected bytecode to be kept at ${out_run}'
}

fn test_o_directory_infers_name() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_o_flag_test', allocator: a) or { panic(err.msg()) }
	prog := write_prog('dir_infer.w', a)
	out_dir := os.join_path(work_dir(a), 'outdir', a)
	os.mkdir_all(out_dir, allocator: a) or { panic(err.msg()) }
	inferred := os.join_path(out_dir, 'dir_infer', a)

	res_bc := os.execute('"${w_bin}" -o "${out_dir}" "${prog}"'@(a), a)
	assert res_bc.exit_code == 0, 'expected success, got:\n${res_bc.output}'
	assert os.is_executable(inferred, a), 'expected an executable at ${inferred}'

	res_exe := os.execute('"${w_bin}" -b c -o "${out_dir}${os.c_path_separator}" run "${prog}"'@(a), a)
	assert res_exe.exit_code == 0, 'expected success, got:\n${res_exe.output}'
	assert res_exe.output.contains('hi from -o'), 'unexpected output:\n${res_exe.output}'
	assert os.is_executable(inferred, a), 'expected executable at ${inferred}'

	missing := os.join_path(work_dir(a), 'no_such_dir', a)
	res_missing := os.execute('"${w_bin}" -o "${missing}${os.c_path_separator}" "${prog}"'@(a), a)
	assert res_missing.exit_code != 0, 'expected failure for a missing output directory'
	assert res_missing.output.contains('does not exist'), 'unexpected error:\n${res_missing.output}'
}

fn test_o_flag_conflicts() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_o_flag_test', allocator: a) or { panic(err.msg()) }
	prog := write_prog('conflict.w', a)
	out := os.join_path(work_dir(a), 'conflict.wbc', a)

	res := os.execute('"${w_bin}" -o "${out}" -save-bc "${out}" "${prog}"'@(a), a)
	assert res.exit_code == 64, 'expected usage error for -o with -save-bc, got:\n${res.output}'

	res_no_input := os.execute('"${w_bin}" -o "${out}"'@(a), a)
	assert res_no_input.exit_code == 64, 'expected usage error for -o without input, got:\n${res_no_input.output}'
}

fn test_o_c_source_wasm32_emcc_is_arch_wasm32() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_o_flag_test', allocator: a) or { panic(err.msg()) }
	prog := os.join_path(work_dir(a), 'emcc_arch.w', a)
	os.write_file(prog, 'fn main() {\n\t\$if @arch.wasm32 {\n\t\tprintln("arch is wasm32")\n\t} \$else {\n\t\tprintln("arch is not wasm32")\n\t}\n}\n', a) or {
		panic(err.msg())
	}
	out := os.join_path(work_dir(a), 'emcc_arch.c', a)

	res := os.execute('"${w_bin}" -os wasm32_emcc -o "${out}" "${prog}"'@(a), a)
	assert res.exit_code == 0, 'expected success for -os wasm32_emcc -o ${out}, got:\n${res.output}'
	source := os.read_file(out, a) or { panic(err.msg()) }
	assert source.contains('arch is wasm32'), 'expected the `@arch.wasm32` branch in:\n${out}'
	assert !source.contains('arch is not wasm32'), 'expected no `\$else` branch in:\n${out}'
}

fn test_o_c_source_wasm32_emcc_uses_run_results_of_host() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_o_flag_test', allocator: a) or { panic(err.msg()) }
	prog := os.join_path(work_dir(a), 'emcc_run.w', a)
	os.write_file(prog, 'struct Point {\n\tx    int\n\tname string\n}\n\nfn make_point() Point {\n\treturn Point{\n\t\tx:    3\n\t\tname: "point name"\n\t}\n}\n\nfn greeting() string {\n\treturn "hello from run"\n}\n\nfn negative() i32 {\n\treturn -123457\n}\n\nfn digits() [3]int {\n\treturn [3]int{7001, 7002, 7003}\n}\n\np :: \$run make_point()\ng :: \$run greeting()\nn :: \$run negative()\nd :: \$run digits()\n\nfn main() {\n\tprintln(g)\n\tprintln(p.name)\n\tprintln(p.x)\n\tprintln(n)\n\tprintln(d[1])\n}\n', a) or {
		panic(err.msg())
	}
	out := os.join_path(work_dir(a), 'emcc_run.c', a)

	res := os.execute('"${w_bin}" -os wasm32_emcc -o "${out}" "${prog}"'@(a), a)
	assert res.exit_code == 0, 'expected success for -os wasm32_emcc -o ${out}, got:\n${res.output}'
	source := os.read_file(out, a) or { panic(err.msg()) }
	assert source.contains('hello from run')
	assert source.contains('point name')
	assert source.contains('-123457')
	assert source.contains('7002')
}

fn test_o_wasm32_emcc_writes_its_files_next_to_the_output() {
	a := context.temp_allocator
	emcc :: os.find_abs_path_of_executable('emcc', a) or {
		assert false, '`emcc` of Emscripten is not in PATH'
		return
	}
	node :: os.find_abs_path_of_executable('node', a) or {
		assert false, '`node` is not in PATH'
		return
	}
	w_bin := build.w(name: 'w_o_flag_test', allocator: a) or { panic(err.msg()) }
	prog := write_prog('emcc_out.w', a)
	data_dir :: os.join_path(work_dir(a), 'emcc_data', a)
	os.mkdir_all(data_dir, allocator: a) or { panic(err.msg()) }
	os.write_file(os.join_path(data_dir, 'x.txt', a), 'x', a) or { panic(err.msg()) }
	out := os.join_path(work_dir(a), 'emcc_out.js', a)
	res := os.execute('${w_bin} -os wasm32_emcc -cc "${emcc}" -ldflags "--preload-file ${data_dir}@/data" -o ${out} ${prog}'@(a), a)
	assert res.exit_code == 0, 'emcc build failed:\n${res.output}'
	// the `.js` loads the `.wasm` and the `.data`
	assert os.is_file(out, a)
	assert os.is_file(os.join_path(work_dir(a), 'emcc_out.wasm', a), a)
	assert os.is_file(os.join_path(work_dir(a), 'emcc_out.data', a), a)
	// Node.js loads the `.data` from the current directory
	run := os.execute('cd ${work_dir(a)} && "${node}" ${out}'@(a), a)
	assert run.exit_code == 0, 'node run failed:\n${run.output}'
	assert run.output.contains('hi from -o'), 'unexpected output:\n${run.output}'
}

fn test_o_wasm32_emcc_html_uses_the_page_template() {
	a := context.temp_allocator
	emcc :: os.find_abs_path_of_executable('emcc', a) or {
		assert false, '`emcc` of Emscripten is not in PATH'
		return
	}
	w_bin := build.w(name: 'w_o_flag_test', allocator: a) or { panic(err.msg()) }
	project :: os.join_path(work_dir(a), 'page_project', a)
	os.mkdir_all(project, allocator: a) or { panic(err.msg()) }
	os.write_file(os.join_path(project, 'page.w', a), 'fn main() {\n\tprintln("hi from a page")\n}\n', a) or {
		panic(err.msg())
	}
	page := os.join_path(project, 'page.html', a)
	cmd :: '${w_bin} -os wasm32_emcc -cc "${emcc}"'@(a)

	// W's HTML page template / `platforms/emscripten/shell.html`
	res := os.execute('${cmd} -o ${page} ${project}'@(a), a)
	assert res.exit_code == 0, 'emcc build failed:\n${res.output}'
	html := os.read_file(page, a) or { panic(err.msg()) }
	assert html.contains('<canvas id="w_gfx_canvas" tabindex="0">'), 'expected the page template of W:\n${html}'

	// Custom project HTML page template
	project_platform :: os.join_path(project, 'platforms', 'emscripten', a)
	os.mkdir_all(project_platform, allocator: a) or { panic(err.msg()) }
	os.write_file(os.join_path(project_platform, 'shell.html', a), '<p>project page</p>\n{{{ SCRIPT }}}\n', a) or {
		panic(err.msg())
	}
	res_project := os.execute('${cmd} -o ${page} ${project}'@(a), a)
	assert res_project.exit_code == 0, 'emcc build failed:\n${res_project.output}'
	assert (os.read_file(page, a) or { '' }).contains('project page'), 'expected the page template of the project'

	// User provided `--shell-file` should be used if provided
	own_page :: os.join_path(work_dir(a), 'own_shell.html', a)
	os.write_file(own_page, '<p>own page</p>\n{{{ SCRIPT }}}\n', a) or { panic(err.msg()) }
	res_own := os.execute('${cmd} -ldflags "--shell-file ${own_page}" -o ${page} ${project}'@(a), a)
	assert res_own.exit_code == 0, 'emcc build failed:\n${res_own.output}'
	assert (os.read_file(page, a) or { '' }).contains('own page'), 'expected the `--shell-file` page'
}
