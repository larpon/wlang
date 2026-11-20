$test {
	os: nix
}
$import os

fn test_run_passes_args_without_shell() {
	res := os.run(['echo', 'a b', '$HOME', "it's"])
	assert res.exit_code == 0
	assert res.output == "a b \$HOME it's\n"
}

fn test_run_exit_code_and_stdin() {
	res := os.run(['sh', '-c', 'read x; echo got \$x; exit 3'], stdin: 'y\n')
	assert res.exit_code == 3
	assert res.output == 'got y\n'
}

fn test_run_closes_stdin() {
	// `cat` reads until the end of its standard input, without a timeout it would wait forever if it was open
	assert os.run(['cat'], stdin: 'a\nb\n').output == 'a\nb\n'
	assert os.run(['cat']).output == ''
}

fn test_run_env_and_work_dir() {
	res := os.run(['sh', '-c', 'echo \$W_OS_RUN_TEST_VAR; pwd'], env: #{'W_OS_RUN_TEST_VAR': 'set'}, work_dir: '/')
	assert res.output == 'set\n/\n'
}

fn test_run_timeout() {
	res := os.run(['sleep', '5'], timeout_ms: 100)
	assert res.timed_out
	assert res.exit_code == -1
}

fn test_run_errors() {
	assert os.run([]string{}).exit_code == -1
	missing := os.run(['w_os_run_test_no_such_program'])
	assert missing.exit_code != 0
}
