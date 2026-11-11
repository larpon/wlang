// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// runner finds `_test.w` files, gulp `$test {}` attributes and runs them with `wlang` :)
$import os
$import mem
$import time
$import w.lexer
$import w.test.attributes

pub c_test_file_suffix :: '_test.w'
pub c_script_test_file_suffix :: '_script_test.w'

pub struct TestFile {
	path     string
	backends string // `$test { backends: ... }`, space or comma separated, `''` for all
	w_flags  string
	os       string
	retry    int
	skip     string
	compare  bool = true // `$test { compare: false }` skips the VM and C output comparison
}

// kind returns `[script]` for a `_script_test.w` file, else `[unit  ]`.
pub fn (tf &TestFile) kind() string {
	return if tf.path.ends_with(c_script_test_file_suffix) { '[script]' } else { '[unit  ]' }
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
	return parse_test_file(path, src, a)
}

// parse_test_file returns the `TestFile` of `path` with the `$test {}` attributes of its source `src`.
pub fn parse_test_file(path string, src string, a mem.Allocator) !TestFile {
	tf := TestFile{
		path: path
	}
	block := attributes_block(src, a)
	if block == '' {
		return tf
	}
	attributes.check_test_block_attributes(block, a) or { return error('${path}: ${err.msg()}'@error) }
	for line in block.split_into_lines(a) {
		l := attributes.strip_test_block_comment(line, a).trim_space(a)
		colon := l.index(':') or { continue }
		key :: l.substr(0, colon, a).trim_space(a)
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
		}
	}
	return tf
}

// attributes_block returns the body of the first `$test {}` block in `src`, found by the lexer the parser uses.
// A source with lexer errors returns `''`, the errors are reported by the test jobs.
fn attributes_block(src string, a mem.Allocator) string {
	l := lexer.make(buffer: src.bytes(a), input_id: 0, allocator: a)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		return ''
	}
	for i := 0; i + 3 < tokens.len; i++ {
		if tokens[i].kind == .dollar && tokens[i + 1].kind == .ident && tokens[i + 1].lexeme == 'test'
			&& tokens[i + 2].kind == .lcbr && tokens[i + 3].kind == .string {
			return tokens[i + 3].lexeme
		}
	}
	return ''
}

pub fn list_contains(list string, name string, a mem.Allocator) bool {
	for item in list.replace(',', ' ', a).fields(a) {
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
	for path in paths {
		if !os.is_dir(path, a) {
			files << path
			continue
		}
		for file in os.walk_ext(path, c_test_file_suffix, allocator: a) {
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
	$if @os.windows {
		return os.quoted_path(s, a)
	}
	escaped :: s.replace("'", "'\\''", a)
	return "'${escaped}'"@(a)
}

pub fn command(wlang string, w_flags string, tf &TestFile, backend string, a mem.Allocator) string {
	// the flags go to `sh` as written, so their quotes and spaces stay intact
	global_flags :: w_flags.trim_space(a)
	file_flags :: tf.w_flags.trim_space(a)
	flags :: '${global_flags} ${file_flags} -b ${backend}'@(a).trim_space(a)
	return '${quote(wlang, a)} ${flags} run ${quote(tf.path, a)}'@(a)
}

pub fn run(cmd string, retry int, a mem.Allocator) JobResult {
	r := JobResult{
		cmd: cmd
	}
	for r.tries <= retry {
		r.tries++
		sw := time.new_stopwatch()
		// eprintln('running: "${cmd}"'@temp) // keep in dual implementation phase
		res :: os.execute(cmd, a)
		r.ms = f64(sw.elapsed().microseconds()) / 1000.0
		r.ok = res.exit_code == 0
		r.output = res.output
		if r.ok {
			break
		}
	}
	return r
}

// report_period returns `W_TEST_REPORT_RUNNING_PERIOD_MS` (default 5 minutes) as `time.Duration` a value of `0` disables reporting.
pub fn report_period(a mem.Allocator) time.Duration {
	ms := os.getenv('W_TEST_REPORT_RUNNING_PERIOD_MS', a) or { '300000'.clone(a) }
	return time.Duration(i64(ms.replace('_', '', a).int()) * i64(time.millisecond))
}
