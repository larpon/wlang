// Test that all programs in `examples/` build (compile) for the VM and C backend.
// NOTE: `tests/wbc/wbc_test.w` tests running them on the VM
$import mem
$import os
$import w.test.build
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

struct SourceBuild {
	root_relative_path string
	flags              string // C source build flags
	vm                 bool // also build for VM
}

// programs where C builds can not be fully tested, because of some reason or limitation, like libraries or OS are not on every host etc.
c_source_builds :: [1]SourceBuild{
	SourceBuild{root_relative_path: 'examples/android/jni_toast/main.w', flags: '-os android -shared -arch arm64'},
}

// source_build_of returns the `c_source_builds` entry of `program` or a normal VM and C build if it has none.
fn source_build_of(program string) SourceBuild {
	for sb in c_source_builds {
		if sb.root_relative_path == program {
			return sb
		}
	}
	return SourceBuild{vm: true}
}

// is_built returns true if `res` is a successful build of `program` (or ends with expected `$error`).
fn is_built(program string, res os.Result) bool {
	if res.exit_code == 0 {
		return true
	}
	for fe in c_errors {
		if fe.root_relative_path == program {
			return res.output.contains(fe.expected_error)
		}
	}
	return false
}

// comptime_loaded_w_files returns absolute paths of files `$load`ed by `files` (some/most are program parts).
fn comptime_loaded_w_files(files []string, a mem.Allocator) []string {
	loaded := []string{@allocator: a}
	for file in files {
		lines :: os.read_lines(file, a) or { panic('${file}: ${err.msg()}') }
		for line in lines {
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
	vm_cmds := []int{@allocator: a} // index in `cmds` of the VM build of each program, -1 if it has none
	c_cmds := []int{@allocator: a} // index in `cmds` of the C build of each program
	for file in files {
		if os.real_path(file, a) in loaded {
			continue
		}
		out :: os.join_path(out_dir, '${programs.len}'@(a), a)
		program := file.substr(int(root.len) + 1, int(file.len), a)
		flags :: defines.faster_exits(program, as_d_flags: true, allocator: a)
		programs << program
		sb := source_build_of(program)
		if sb.vm {
			vm_cmds << cmds.len
			cmds << '"${w_bin}" ${flags} -o "${out}.wbc" "${file}"'@(a)
		} else {
			vm_cmds << -1
		}
		c_cmds << cmds.len
		if sb.root_relative_path != '' {
			cmds << '"${w_bin}" ${flags} ${sb.flags} -b c -o "${out}.c" "${file}"'@(a)
		} else {
			cmds << '"${w_bin}" ${flags} -b c -o "${out}" "${file}"'@(a)
		}
	}
	assert programs.len > 0, 'no programs found in examples/'
	for fe in c_errors {
		assert fe.root_relative_path in programs, '${fe.root_relative_path} is in `c_errors` but not encountered in examples/ it should be removed from `c_errors`'
	}
	for sb in c_source_builds {
		assert sb.root_relative_path in programs, '${sb.root_relative_path} is in `c_source_builds` but not encountered in examples/ it should be removed from `c_source_builds`'
	}

	results :: jobs.execute(cmds, allocator: a)
	errs := []string{@allocator: a}
	for i, program in programs {
		vm_i := vm_cmds[i]
		c_i := c_cmds[i]
		vm_built := true
		if vm_i >= 0 {
			vm := results[vm_i]
			vm_built = is_built(program, vm)
			if !vm_built {
				errs << '${program}: VM build exit ${vm.exit_code} `${cmds[vm_i]}`\n${vm.output}'@(a)
			}
		}
		c := results[c_i]
		c_built := is_built(program, c)
		if !c_built {
			errs << '${program}: C build exit ${c.exit_code} `${cmds[c_i]}`\n${c.output}'@(a)
		}
		if vm_built && c_built {
			eprintln('[OK] ${program}'@(a))
		}
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} build(s) of ${programs.len} example program(s) failed'
	}
}
