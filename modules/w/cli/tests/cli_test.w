$import mem
$import os
$import w.cli

fn test_env_flags_are_split_like_a_shell() ! {
	a := mem.default_allocator()
	env_name :: 'W_CLI_TEST_FLAGS_${os.getpid()}'@(a)
	os.setenv(env_name, "-d 'MSG=a b' -v", true)
	defer {
		os.unsetenv(env_name)
	}
	flags := [
		cli.Flag{name: 'define', short: 'd', kind: .list, help: 'a define'},
		cli.Flag{name: 'verbose', short: 'v', kind: .toggle, help: 'more output'},
	]
	p := cli.parse(['-d', 'X'], flags, env: env_name, allocator: a)!
	assert p.values.len == 3
	assert p.values[0].name == 'define' && p.values[0].value == 'MSG=a b'
	assert p.values[1].name == 'verbose'
	assert p.values[2].name == 'define' && p.values[2].value == 'X'
}
