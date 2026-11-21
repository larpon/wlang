$test {
	os: nix
}
$import os
$import complete

fn complete_in_bash(dir string, words []string, cword int, reply string, bash_completion string, line string) string {
	a :: context.temp_allocator
	script := r'cd "$W_DIR" || exit 1
export PATH="$W_DIR/bin:$PATH"
if [[ -n $W_BASH_COMPLETION ]]; then
	source "$W_BASH_COMPLETION"
fi
source "$W_DIR/demo.bash"
COMP_WORDS=("$@")
COMP_CWORD=$W_CWORD
COMP_LINE="${W_LINE:-$*}"
COMP_POINT=${#COMP_LINE}
_demo_complete
printf "%s\n" "${COMPREPLY[@]}" | LC_ALL=C sort'
	args := ['bash', '--norc', '--noprofile', '-c', script, 'bash']
	for word in words {
		args << word
	}
	res := os.run(args,
		env:       #{
			'W_DIR': dir
			'W_CWORD': cword.str(a)
			'W_REPLY': reply
			'W_BASH_COMPLETION': bash_completion
			'W_LINE': line
		}
		allocator: a
	)
	assert res.exit_code == 0, res.output
	return res.output
}

fn sent_words(dir string) string {
	return os.read_file(os.join_path(dir, 'args', context.temp_allocator), context.temp_allocator) or { '' }
}

fn test_bash_script() {
	a :: context.temp_allocator
	os.find_abs_path_of_executable('bash', a) or {
		println('bash not found, skipping')
		return
	}
	dir := os.join_path(os.w_tmp_dir(a), 'complete_bash_test_${os.getpid()}'@temp, a)
	os.rmdir_all(dir, a) or {}
	os.mkdir_all(os.join_path(dir, 'bin', a))!
	os.mkdir_all(os.join_path(dir, 'my dir', 'sub', a))!
	os.mkdir_all(os.join_path(dir, 'a.w.d', a))!
	for file in ['x.w', 'y.txt', 'my dir/z.w', 'it\'s.w'] {
		os.write_file(os.join_path(dir, file, a), '', a)!
	}

	demo := os.join_path(dir, 'bin', 'demo', a)
	os.write_file(demo, '#!/bin/sh\nprintf "[%s]" "\$@" > "\$W_DIR/args"\nprintf "%s\\n" "\$W_REPLY"\n', a)!
	os.chmod(demo, 0o755)!
	demo_command := complete.Command{
		name: 'demo'
	}
	setup := demo_command.setup_script('bash') or { panic(err.msg()) }
	os.write_file(os.join_path(dir, 'demo.bash', a), setup, a)!

	assert complete_in_bash(dir, ['demo', '-o'], 1, '-os\tthe OS\n-out\n:none', '', '') == '-os\n-out\n'
	assert sent_words(dir) == '[complete][--][demo][-o]'
	// empty word should reach completion as well
	assert complete_in_bash(dir, ['demo', '-os', ''], 2, 'linux\n:none', '', '') == 'linux\n'
	assert sent_words(dir) == '[complete][--][demo][-os][]'
	// candidates are not evaluated by the shell
	assert complete_in_bash(dir, ['demo', ''], 1, "it's\n\$(touch pwned)\n*\n:none", '', '') == "\$(touch pwned)\n*\nit's\n"
	assert !os.exists(os.join_path(dir, 'pwned', a))
	// no file names if reply has no candidates and no paths
	assert complete_in_bash(dir, ['demo', ''], 1, ':none', '', '') == '\n'
	assert complete_in_bash(dir, ['demo', ''], 1, ':dirs', '', '') == 'a.w.d\nbin\nmy dir\n'
	assert complete_in_bash(dir, ['demo', 'my'], 1, ':dirs', '', '') == 'my dir\n'
	assert complete_in_bash(dir, ['demo', 'my\\ d'], 1, ':files', '', '') == 'my dir\n'
	assert complete_in_bash(dir, ['demo', 'my dir/'], 1, ':files', '', '') == 'my dir/sub\nmy dir/z.w\n'
	assert complete_in_bash(dir, ['demo', '"my dir/s'], 1, ':files', '', '') == 'my dir/sub\n'
	assert complete_in_bash(dir, ['demo', 'my dir/'], 1, ':files .w', '', '') == 'my dir/sub\nmy dir/z.w\n'
	assert complete_in_bash(dir, ['demo', ''], 1, 'run\n:files .w .txt', '', '') == "a.w.d\nbin\nit's.w\nmy dir\nrun\nx.w\ny.txt\n"
	assert complete_in_bash(dir, ['demo', 'i'], 1, ':files .w', '', '') == "it's.w\n"
	assert complete_in_bash(dir, ['demo', './'], 1, ':files .txt', '', '') == './a.w.d\n./bin\n./my dir\n./y.txt\n'
	assert complete_in_bash(dir, ['demo', 'nothing/'], 1, ':files', '', '') == '\n'

	flag_setup := demo_command.setup_script('bash', request: '--complete') or { panic(err.msg()) }
	os.write_file(os.join_path(dir, 'demo.bash', a), flag_setup, a)!
	assert complete_in_bash(dir, ['demo', 'x'], 1, 'xy\n:none', '', '') == 'xy\n'
	assert sent_words(dir) == '[--complete][--][demo][x]'
	setup = demo_command.setup_script('bash') or { panic(err.msg()) }
	os.write_file(os.join_path(dir, 'demo.bash', a), setup, a)!

	// bash should split words at `=` and `:` and replace the part after last entry
	bash_completion := '/usr/share/bash-completion/bash_completion'
	if !os.exists(bash_completion) {
		return
	}
	assert complete_in_bash(dir, ['demo', '-os', '=', 'li'], 3, '-os=linux\n:none', bash_completion, 'demo -os=li') == 'linux\n'
	assert sent_words(dir) == '[complete][--][demo][-os=li]'
	assert complete_in_bash(dir, ['demo', '-os', '='], 2, '-os=linux\n:none', bash_completion, 'demo -os=') == 'linux\n'
	assert complete_in_bash(dir, ['demo', '-o', '=', 'my'], 3, ':dirs', bash_completion, 'demo -o=my') == 'my dir\n'
	assert complete_in_bash(dir, ['demo', 'a', ':', 'b'], 3, 'a:bc\n:none', bash_completion, 'demo a:b') == 'bc\n'
	os.rmdir_all(dir, a) or {}
}
