// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// test is the runtime code for `_test.w` files.
// * Parser generates a `main` calling `start`, `fn_start`/`fn_end` per `test_` fn and `finish`
// * CAT rewrite `assert`s into `assert_fail` calls
$import os
$import mem

__test_file := ''
__test_fn := ''
__test_only_fn := ''
__test_fns := 0
__test_failed_fns := 0
__test_fn_failed := false

pub fn start(file string) {
	__test_file = file
	if only := os.getenv('W_TEST_ONLY_FN', mem.default_allocator()) {
		__test_only_fn = only
		// NOTE: W_TEST_ONLY_FN is only for this test/file. Unset it so any tests, runned by this test, does not inherit
		os.unsetenv('W_TEST_ONLY_FN')
	}
}

pub fn fn_start(name string) bool {
	if __test_only_fn != '' {
		globs := __test_only_fn.split(',')
		defer {
			globs.free()
		}
		found := false
		for glob in globs {
			if name.match_glob(glob) {
				found = true
				break
			}
		}
		if !found {
			return false
		}
	}
	__test_fn = name
	__test_fn_failed = false
	__test_fns++
	return true
}

pub fn fn_end() {
	if __test_fn_failed {
		__test_failed_fns++
	}
	__test_fn = ''
}

// fn_error `eprintln`s error `msg` returned by the current `test_` fn.
pub fn fn_error(line int, msg string) {
	eprintln('${__test_file}:${line}: ✗ fn ${__test_fn}'@temp)
	eprintln('    > failed propagation with error: ${msg}'@temp)
	__test_fn_failed = true
}

// assert_fail `eprint`s a failed `assert` (`src`), `left` and `right` are the operand values of a failed comparison.
pub fn assert_fail(line int, fn_name string, src string, left string, right string, msg string) {
	if fn_name == '' {
		eprintln('${__test_file}:${line}: ✗ script'@temp)
	} else {
		eprintln('${__test_file}:${line}: ✗ fn ${fn_name}'@temp)
	}
	eprintln('   > assert ${src}'@temp)
	if left != '' || right != '' {
		eprintln('     Left value: ${left}'@temp)
		eprintln('    Right value: ${right}'@temp)
	}
	if msg != '' {
		eprintln('        Message: ${msg}'@temp)
	}
	__test_fn_failed = true
}

// assert_fail_exit calls `assert_fail` (`assert` outside a `test_` fn) and end the program.
pub fn assert_fail_exit(line int, fn_name string, src string, left string, right string, msg string) {
	assert_fail(line, fn_name, src, left, right, msg)
	if __test_fn != '' {
		fn_end()
	}
	finish()
	exit(1)
}

// require_display returns an error if no display (monitor) is available, e.g. for tests that open windows.
pub fn require_display() ! {
	if !display_available() {
		return error('no display available (`DISPLAY` / `WAYLAND_DISPLAY` are not set)'@error)
	}
}

// display_available returns `true` if at least one display (monitor) is available.
fn display_available() bool {
	$if @os.windows || @os.macos {
		// TODO: count the monitors (e.g. `GetSystemMetrics(SM_CMONITORS)` on Windows), assumes one for now
		return true
	} $else {
		// X11 / Wayland
		a := mem.default_allocator()
		for _, key in [2]string{'DISPLAY', 'WAYLAND_DISPLAY'} {
			value := os.getenv(key, a) or { continue }
			is_set := value != ''
			a.free(value.str)
			if is_set {
				return true
			}
		}
		return false
	}
}

// asan_available returns `true` if the (runtime) platform has a `gcc` available that can build programs with AddressSanitizer/LeakSanitizer
pub fn asan_available() bool {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	if os.execute('gcc -v', a).exit_code != 0 {
		return false
	}
	src := os.join_path(os.w_tmp_dir(a), 'w_asan_probe_${os.getpid()}.c'@(a), a)
	os.write_file(src, 'int main(){volatile char* p=(char*)__builtin_malloc(8); if(p)p[0]=1; return 0;}', a) or {
		return false
	}
	bin := '${src}.bin'@(a)
	defer {
		os.rm(src, a) or {}
		os.rm(bin, a) or {}
	}
	if os.execute('gcc -fsanitize=address,leak -g "${src}" -o "${bin}"'@(a), a).exit_code != 0 {
		return false
	}
	return os.execute('"${bin}"'@(a), a).output.contains('LeakSanitizer')
}

// finish `eprintln`s failed `test_` fns and exits with `1`.
pub fn finish() {
	if __test_failed_fns > 0 {
		eprintln('${__test_file}: ${__test_failed_fns} of ${__test_fns} test fns failed'@temp)
		exit(1)
	}
}
