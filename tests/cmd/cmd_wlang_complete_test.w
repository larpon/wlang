// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.test.build

fn complete_words(w_bin string, words []string) string {
	args := [w_bin, 'complete', '--', 'wlang']
	for word in words {
		args << word
	}
	res := os.run(args, allocator: context.temp_allocator)
	assert res.exit_code == 0, res.output
	return res.output
}

fn test_complete() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_complete_test', allocator: a) or { panic(err.msg()) }
	assert complete_words(w_bin, ['r']) == 'run\trun a W program\n:files .w\n'
	assert complete_words(w_bin, ['-os', 'w']) == 'windows\nwasm32_emcc\n:none\n'
	assert complete_words(w_bin, ['-b=j']) == '-b=jit\n:none\n'
	assert complete_words(w_bin, ['-show']) == '-show-cc\tprint the C compiler commands\n:none\n'

	assert complete_words(w_bin, ['-h']) == '-help\tshow this help\n-h\tshow this help\n:none\n'
	assert complete_words(w_bin, ['run', '']) == ':files .w\n'
	assert complete_words(w_bin, ['run', 'x.w', '']) == ':files\n'
	assert complete_words(w_bin, ['run', 'x.w', '-']) == ':files\n'
	assert complete_words(w_bin, ['fmt', '-']) == '-w\twrite the formatted code to the files\n-verify\texit with 1 if a file is not formatted\n-help\tshow the help\n-h\tshow the help\n:none\n'
	assert complete_words(w_bin, ['-prod', 'fmt', '-p']) == ':none\n'
	assert complete_words(w_bin, ['doctor', '-j']) == '-json\tprint the information as JSON\n:none\n'

	setup := os.run([w_bin, 'complete', 'setup', 'bash'], allocator: a)
	assert setup.exit_code == 0, setup.output
	assert setup.output.starts_with('# bash completion for ')
	assert setup.output.contains(r' complete -- "${words[@]:0:cword}" "$cur"')
	usage := os.run([w_bin, 'complete'], allocator: a)
	assert usage.exit_code == 64
	assert usage.output.contains(' complete setup [bash|zsh|fish|powershell]')
}

fn test_complete_android() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_complete_test', allocator: a) or { panic(err.msg()) }
	assert complete_words(w_bin, ['android', 'li']) == 'list\tlist NDKs, API levels, build-tools, devices or AVDs\n:none\n'
	assert complete_words(w_bin, ['android', 'list', 'a']) == 'apis\navds\n:none\n'
	assert complete_words(w_bin, ['android', 'sign', '']) == ':files .apk .aab\n'
	assert complete_words(w_bin, ['-prod', '-b', 'c', 'android', 'li']) == 'list\tlist NDKs, API levels, build-tools, devices or AVDs\n:none\n'
	assert complete_words(w_bin, ['run', 'android', '']) == ':files\n'
}
