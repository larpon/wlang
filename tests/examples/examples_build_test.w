// Test that all programs in `examples/` build (compile) for the VM and C backend.
// NOTE: `tests/wbc/wbc_test.w` tests running them on the VM
$import mem
$import os
$import w.build
$import w.test.defines
$import w.util.jobs

c_load_prefix :: "\$load '"

struct FileError {
	root_relative_path string
	expected_error     string
}

c_errors :: [1]FileError{
	FileError{root_relative_path: 'examples/gfx/compile_time_invaders.w', expected_error: 'error: MISSION FAILED: The invaders win.'},
}

// is_built returns true if `res` is a successful build of `program` (or ends with expected `$error`).
fn is_built(program string, res os.Result) bool {
	if res.exit_code == 0 {
		return true
	}
	for _, fe in c_errors {
		if fe.root_relative_path == program {
			return res.output.contains(fe.expected_error)
		}
	}
	return false
}

// comptime_loaded_w_files returns absolute paths of files `$load`ed by `files` (some/most are program parts).
fn comptime_loaded_w_files(files []string, a mem.Allocator) []string {
	loaded := []string{@allocator: a}
	for _, file in files {
		lines :: os.read_lines(file, a) or { panic('${file}: ${err.msg()}') }
		for _, line in lines {
			if !line.starts_with(c_load_prefix) {
				continue
			}
			rel := line.all_after(c_load_prefix, a).all_before("'", a)
			loaded << os.real_path(os.join_path(os.dir(file, a), rel, a), a)
		}
	}
	return loaded
}

fn test_examples_build() {
	a := context.temp_allocator
	w_bin :: build.w(name: 'w_for_examples_build_test', allocator: a) or { panic(err.msg()) }

	root := os.dir(@w.modules, a)
	files := os.walk_ext(os.join_path(root, 'examples', a), '.w', allocator: a)
	loaded :: comptime_loaded_w_files(files, a)

	// NOTE: PID to keep VM and C run separate
	out_dir := os.join_path(os.w_tmp_dir(a), '${os.getpid()}_w_examples_build_test'@(a), a)
	os.mkdir_all(out_dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(out_dir, a) or {}
	}

	programs := []string{@allocator: a}
	cmds := []string{@allocator: a}
	for _, file in files {
		if os.real_path(file, a) in loaded {
			continue
		}
		out :: os.join_path(out_dir, '${programs.len}'@(a), a)
		program := file.substr(int(root.len) + 1, int(file.len), a)
		flags :: defines.faster_exits(program, as_d_flags: true, allocator: a)
		programs << program
		cmds << '"${w_bin}" ${flags} -o "${out}.wbc" "${file}"'@(a)
		cmds << '"${w_bin}" ${flags} -b c -o "${out}" "${file}"'@(a)
	}
	assert programs.len > 0, 'no programs found in examples/'
	for _, fe in c_errors {
		assert fe.root_relative_path in programs, '${fe.root_relative_path} is in `c_errors` but not encountered in examples/ it should be removed from `c_errors`'
	}

	results :: jobs.execute(cmds, allocator: a)
	errs := []string{@allocator: a}
	for i, program in programs {
		vm := results[i * 2]
		c := results[i * 2 + 1]
		vm_built :: is_built(program, vm)
		c_built := is_built(program, c)
		if !vm_built {
			errs << '${program}: VM build exit ${vm.exit_code} `${cmds[i * 2]}`\n${vm.output}'@(a)
		}
		if !c_built {
			errs << '${program}: C build exit ${c.exit_code} `${cmds[i * 2 + 1]}`\n${c.output}'@(a)
		}
		if vm_built && c_built {
			eprintln('[OK] ${program}'@(a))
		}
	}

	if errs.len > 0 {
		for _, e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} build(s) of ${programs.len} example program(s) failed'
	}
}
