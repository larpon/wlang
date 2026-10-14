// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// runner finds `_test.w` files, gulp `$test {}` attributes and runs them with `wlang` :)
$import os
$import mem
$import time

pub c_test_file_suffix :: '_test.w'
pub c_script_test_file_suffix :: '_script_test.w'

pub c_backend_names :: ['vm', 'c']

pub struct TestFile {
	path     string
	backends string // `$test { backends: ... }`, space or comma separated, `''` for all
	w_flags  string
	os       string
	retry    int
	skip     string
	compare  bool = true // `$test { compare: false }` skips the VM and C output comparison
}

// kind returns `[script ]` for a `_script_test.w` file, else `[program]`.
pub fn (tf &TestFile) kind() string {
	return if tf.path.ends_with(c_script_test_file_suffix) { '[script ]' } else { '[program]' }
}

// JobResult is the outcome of running a test file on one backend.
pub struct JobResult {
	ok      bool
	skipped bool
	ms      f64
	output  string
	cmd     string
	tries   int
}

pub fn read_test_file(path string, a mem.Allocator) !TestFile {
	src := os.read_file(path, a)!
	block := attributes_block(src, a)
	tf := TestFile{
		path: path
	}
	if block == '' {
		return tf
	}
	for _, line in block.split_into_lines(a) {
		l := line.all_before('//', a).trim_space(a)
		if l == '' {
			continue
		}
		colon := l.index(':') or { return error('${path}: expected `key: value` in `$test {}`, got `${l}`'@error) }
		key := l.substr(0, colon, a).trim_space(a)
		value := l.substr(colon + 1, int(l.len), a).trim_space(a)
		if key == 'backends' {
			tf.backends = value
		} else if key == 'w_flags' {
			tf.w_flags = value
		} else if key == 'os' {
			tf.os = value
		} else if key == 'retry' {
			tf.retry = value.int()
		} else if key == 'skip' {
			tf.skip = value
		} else if key == 'compare' {
			tf.compare = value != 'false'
		} else {
			return error('${path}: unknown `$test {}` key `${key}`'@error)
		}
	}
	return tf
}

fn attributes_block(src string, a mem.Allocator) string {
	start := src.index('\x24test') or { return '' }
	rest := src.substr(start, int(src.len), a)
	lcbr := rest.index('{') or { return '' }
	rcbr := rest.index('}') or { return '' }
	if rcbr < lcbr {
		return ''
	}
	return rest.substr(lcbr + 1, rcbr, a)
}

pub fn list_contains(list string, name string, a mem.Allocator) bool {
	for _, item in list.replace(',', ' ', a).fields(a) {
		if item == name {
			return true
		}
	}
	return false
}

pub fn (tf &TestFile) runs_on(backend string, a mem.Allocator) bool {
	return tf.backends == '' || list_contains(tf.backends, backend, a)
}

pub fn (tf &TestFile) skip_reason(a mem.Allocator) string {
	if tf.skip != '' {
		return tf.skip
	}
	if tf.os != '' {
		user_os := os.user_os()
		if !list_contains(tf.os, user_os, a) && !(user_os != 'windows' && list_contains(tf.os, 'nix', a)) {
			return 'os: ${tf.os}'@(a)
		}
	}
	return ''
}

pub fn collect_files(paths []string, a mem.Allocator) []string {
	files := []string{@allocator: a}
	for _, path in paths {
		if !os.is_dir(path, a) {
			files << path
			continue
		}
		for _, file in os.walk_ext(path, c_test_file_suffix, allocator: a) {
			if file.contains('/testdata/') || file.contains('\\testdata\\') {
				continue
			}
			files << if file.starts_with('./') { file.substr(2, int(file.len), a) } else { file }
		}
	}
	files.sort()
	return files
}

pub fn quote(s string, a mem.Allocator) string {
	escaped := s.replace("'", "'\\''", a)
	return "'${escaped}'"@(a)
}

pub fn command(wlang string, w_flags string, tf &TestFile, backend string, a mem.Allocator) string {
	flags := '${w_flags} ${tf.w_flags} -b ${backend}'@(a)
	return '${quote(wlang, a)} ${flags.fields(a).join(' ', a)} run ${quote(tf.path, a)}'@(a)
}

pub fn run(cmd string, retry int, a mem.Allocator) JobResult {
	r := JobResult{
		cmd: cmd
	}
	for r.tries <= retry {
		r.tries++
		sw := time.new_stopwatch()
		// eprintln('running: "${cmd}"'@temp) // keep in dual implementation phase
		res := os.execute(cmd, a)
		r.ms = f64(sw.elapsed().microseconds()) / 1000.0
		r.ok = res.exit_code == 0
		r.output = res.output
		if r.ok {
			break
		}
	}
	return r
}
