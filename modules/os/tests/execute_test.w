$import os

fn test_execute() {
	r :: os.execute('echo hello', context.@allocator)
	assert r.exit_code == 0
	assert r.output == 'hello\n'

	err :: os.execute('echo oops 1>&2', context.@allocator)
	assert err.exit_code == 0
	assert err.output == 'oops\n'

	bad :: os.execute('sh -c "exit 7"', context.@allocator)
	assert bad.exit_code == 7
	assert bad.output.len == 0

	failed :: os.execute('false', context.@allocator)
	assert failed.exit_code == 1

	big :: os.execute('seq 1 5000', context.@allocator)
	assert big.exit_code == 0
	assert big.output.len == 23893

	r2 :: os.execute('echo hello2')
	assert r2.exit_code == 0
	assert r2.output == 'hello2\n'
}
