$test {
	backends: c
	os: nix
}
$import w.build

fn test_run() {
	out := build.run(['sh', '-c', 'echo \$W_APP_TEST_VAR; exit 2'], env: #{'W_APP_TEST_VAR': 'set'})
	assert out.exit_code == 2
	assert out.output == 'set\n'
}

fn test_run_or_error() {
	build.run_or_error(['false']) or {
		assert err.msg().contains('failed with exit code 1')
		return
	}
	assert false
}

fn test_command_line_quotes_and_masks() {
	line := build.command_line(['apksigner', '--ks-pass', 'pass:secret', 'a b'], ['pass:secret'])
	assert line == "apksigner --ks-pass *** 'a b'"
}

fn test_run_jobs() {
	jobs := [
		build.Job{args: ['true']},
		build.Job{args: ['sh', '-c', 'exit 0']},
	]
	build.run_jobs(jobs)!
	build.run_jobs([build.Job{args: ['false']}]) or {
		assert err.msg().contains('`false` failed')
		return
	}
	assert false
}
