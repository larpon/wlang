$import os
$import time
$import w.test.runner

fn test_block_in_comment_is_skipped() ! {
	src := '// a `\x24test { skip: x }` in a comment\n\x24test {\n\tw_flags: -d x=1\n}\n'
	tf :: runner.parse_test_file('a_test.w', src, context.temp_allocator)!
	assert tf.w_flags == '-d x=1'
	assert tf.skip == ''
}

fn test_block_in_string_is_skipped() ! {
	src := "s := '\n\x24test {\n\tskip: x\n}\n'\n"
	tf :: runner.parse_test_file('a_test.w', src, context.temp_allocator)!
	assert tf.skip == ''
}

fn test_no_block() ! {
	tf :: runner.parse_test_file('a_test.w', 'fn test_x() {}\n', context.temp_allocator)!
	assert tf.backends == ''
	assert tf.compare
}

fn test_all_keys() ! {
	src := '\x24test {\n\tbackends: c // only C\n\tos: nix\n\tretry: 2\n\tskip: slow\n\tcompare: false\n}\n'
	tf := runner.parse_test_file('a_test.w', src, context.temp_allocator)!
	assert tf.backends == 'c'
	assert tf.os == 'nix'
	assert tf.retry == 2
	assert tf.skip == 'slow'
	assert !tf.compare
	assert tf.runs_on('c', context.temp_allocator)
	assert !tf.runs_on('vm', context.temp_allocator)
}

fn test_comment_rules() ! {
	src := '\x24test {\n\t// w_flags: -d no=1\n\tw_flags: -d url=http://x -d q="a //b" // comment\n}\n'
	tf :: runner.parse_test_file('a_test.w', src, context.temp_allocator)!
	assert tf.w_flags == '-d url=http://x -d q="a //b"'
}

fn invalid_attributes_error(src string) string {
	runner.parse_test_file('a_test.w', src, context.temp_allocator) or { return err.msg() }
	return ''
}

fn test_invalid_attributes_error() {
	assert invalid_attributes_error('\x24test {\n\tbackends: cc\n}\n') == 'a_test.w: unknown backend `cc` in `\x24test {}` key `backends`, use `vm`, `c` and/or `jit`'
}

fn test_command_keeps_quoted_flags() {
	tf := runner.TestFile{
		path:    'x_test.w'
		w_flags: '-cc "gcc -Werror=no-such-warning" -d gap="a  b"'
	}
	cmd :: runner.command('wlang', " -d g='x  y' ", &tf, 'c', context.temp_allocator)
	assert cmd == "'wlang' -d g='x  y' -cc \"gcc -Werror=no-such-warning\" -d gap=\"a  b\" -b c run 'x_test.w'"
}

fn test_command_without_flags() {
	tf := runner.TestFile{
		path: 'x_test.w'
	}
	assert runner.command('wlang', '', &tf, 'vm', context.temp_allocator) == "'wlang' -b vm run 'x_test.w'"
}

fn test_report_period() {
	a := context.temp_allocator
	os.setenv('W_TEST_REPORT_RUNNING_PERIOD_MS', '1_500', true)
	assert i64(runner.report_period(a)) == 1500 * i64(time.millisecond)
	os.setenv('W_TEST_REPORT_RUNNING_PERIOD_MS', '0', true)
	assert i64(runner.report_period(a)) == 0
	os.unsetenv('W_TEST_REPORT_RUNNING_PERIOD_MS')
	assert i64(runner.report_period(a)) == 5 * 60 * 1000 * i64(time.millisecond)
}
