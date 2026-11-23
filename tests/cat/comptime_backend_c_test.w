// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c // mostly OS processes doing thread work
}

$import mem
$import os
$import w
$import w.cgen
$import w.code
$import w.exe
$import w.util.jobs

c_common_tests_path :: '${@code.dir}/../common'

// build_comptime_backend_run builds the `testdata/comptime_backend_run.w` helper and returns the path to its binary.
fn build_comptime_backend_run(a mem.Allocator) string {
	w_exe :: exe.w(allocator: a) or { panic(err.msg()) }
	src :: os.join_path(@code.dir, 'testdata', 'comptime_backend_run.w', a)
	// NOTE: PID to keep parallel runs separate
	bin :: os.join_path(os.w_tmp_dir(a), 'comptime_backend_run_${os.getpid()}'@(a), a)
	res :: os.execute('"${w_exe}" -b c -o "${bin}" "${src}"'@(a), a)
	assert res.exit_code == 0, 'building ${src} failed:\n${res.output}'
	return bin
}

fn comptime_run_files(a mem.Allocator) []string {
	files := []string{@allocator: a}
	for file in os.walk_ext(c_common_tests_path, '.w', allocator: a) {
		name := os.file_name(file, a)
		if name.starts_with('error_') || name.contains('_infinite_') {
			continue
		}
		source := os.read_file(file, a) or { continue }
		// TODO: Admittedly this is a bit too much heuristic logic - maybe add an inspect/feature mode to W for
		// dumping/querying information about programs like what modules are imported, "does it use $run", how many functions
		// does this code have, etc. etc.
		if !source.contains('\$run') {
			continue
		}
		files << file
	}
	return files
}

fn test_comptime_backends_agree() {
	a := context.temp_allocator
	cgen.cc_command('', false, a) or {
		assert false, 'no C compiler available: ${err.msg()}'
		return
	}
	files :: comptime_run_files(a)
	assert files.len > 0, 'no `\$run` test files found in ${c_common_tests_path}'
	eprintln('[INFO] ${files.len} `\$run` test files')

	// run each in child process so the OS reclaims memory on exit...
	bin := build_comptime_backend_run(a)
	defer {
		os.rm(bin, a) or {}
	}

	// the helper writes each program's output to its own file, so compiler notes on stdout/stderr are not compared
	out_dir := os.join_path(os.w_tmp_dir(a), 'comptime_backend_c_${os.getpid()}'@(a), a)
	os.mkdir_all(out_dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(out_dir, a) or {}
	}
	cmds := []string{@allocator: a}
	for i, file in files {
		cmds << '"${bin}" vm "${file}" "${os.join_path(out_dir, '${i}_vm.txt'@(a), a)}"'@(a)
		cmds << '"${bin}" c "${file}" "${os.join_path(out_dir, '${i}_c.txt'@(a), a)}"'@(a)
		cmds << '"${bin}" jit "${file}" "${os.join_path(out_dir, '${i}_jit.txt'@(a), a)}"'@(a)
	}
	results :: jobs.execute(cmds, allocator: a)

	errs := []string{@allocator: a}
	for i, file in files {
		vm_res :: results[i * 3]
		c_res :: results[i * 3 + 1]
		jit_res :: results[i * 3 + 2]
		if vm_res.exit_code != 0 {
			errs << '[ERROR] ${file}:\ncomptime VM: ${vm_res.output}'@(a)
			continue
		}
		if c_res.exit_code != 0 {
			errs << '[ERROR] ${file}:\ncomptime C: ${c_res.output}'@(a)
			continue
		}
		if jit_res.exit_code != 0 {
			errs << '[ERROR] ${file}:\ncomptime jit: ${jit_res.output}'@(a)
			continue
		}
		vm_out :: os.read_file(os.join_path(out_dir, '${i}_vm.txt'@(a), a), a) or { panic(err.msg()) }
		c_out :: os.read_file(os.join_path(out_dir, '${i}_c.txt'@(a), a), a) or { panic(err.msg()) }
		if vm_out != c_out {
			errs << '[ERROR] ${file}:\nstdout differs:\n--- comptime VM ---\n${vm_out}\n--- comptime C ---\n${c_out}'@(a)
		}
		jit_out :: os.read_file(os.join_path(out_dir, '${i}_jit.txt'@(a), a), a) or { panic(err.msg()) }
		if vm_out != jit_out {
			errs << '[ERROR] ${file}:\nstdout differs:\n--- comptime VM ---\n${vm_out}\n--- comptime jit ---\n${jit_out}'@(a)
		}
	}
	if errs.len > 0 {
		for e in errs {
			eprintln(e)
		}
		panic('[ERROR] ${errs.len} of ${files.len} `\$run` test file(s) differ between comptime backends')
	}
	assert true
}

fn test_comptime_run_rejects_non_value_results() {
	sources :: #{
		c_ref_field_result_source: 'field "Node.next": (run.w:'
		c_array_field_result_source: '"[]int" is not a primitive, `string`, struct or fixed-size array'
	}
	for source, reason in sources {
		for backend in [w.Backend.vm, .c, .jit] {
			code.transpile_c(
				input:                w.Input{
					source: source
					type:   .code
				}
				comptime_backend:     backend
				has_comptime_backend: true
			) or {
				assert err.msg().contains('(no references)'), err.msg()
				assert err.msg().contains(reason), err.msg()
				continue
			}
			assert false, 'expected `\$run` to reject the result type of:\n${source}'
		}
	}
}

c_ref_field_result_source :: r'struct Node {
	value int
	next  &Node
}

fn make() Node {
	return Node{}
}

x :: $run make()

fn main() {
	println(x.value)
}
'

c_array_field_result_source :: r'struct Row {
	cells [2][]int
}

fn make() Row {
	return Row{}
}

x :: $run make()

fn main() {
	println(x.cells.len)
}
'

c_arch_run_source :: r'fn arch_name() string {
	$if @arch.arm64 {
		return "run_on_arm64"
	}
	return "run_on_other"
}

fn main() {
	$if @os.android {
		println($run arch_name())
	}
}
'

fn test_comptime_host_results_shared_by_targets() {
	expected :: #{
		'arm64': 'run_on_arm64'
		'amd64': 'run_on_other'
	}

	exec_results := code.transpile_c_host(
		input:   w.Input{
			source: c_arch_run_source
			type:   .code
		}
		defines: #{
			w.c_target_os_define: w.c_os_android
			w.c_target_arch_define: 'arm64'
		}
	)
	defer {
		exec_results.free()
	}
	for arch, text in expected {
		res := code.transpile_c_target(code.Config{
			input:   w.Input{
				source: c_arch_run_source
				type:   .code
			}
			defines: #{
				w.c_target_os_define: w.c_os_android
				w.c_target_arch_define: arch
			}
		}, exec_results) or { panic(err.msg()) }
		assert res.source.contains(text), 'C of ${arch} has no "${text}"'
	}
}
