$import complete

fn demo_command() complete.Command {
	return complete.Command{
		name:     'demo'
		flags:    [
			complete.Flag{name: '-v', short: '-V', help: 'verbose output'},
			complete.Flag{name: '-os', help: 'target OS\nsecond line', has_arg: true, arg: complete.Arg{words: ['linux', 'windows', 'macos']}},
			complete.Flag{name: '-o', has_arg: true, arg: complete.Arg{files: true}},
		]
		commands: [
			complete.Command{name: 'run', help: 'run a program', flags: [complete.Flag{name: '-watch'}], args: complete.Arg{extensions: ['.w']}},
			complete.Command{name: 'android', commands: [complete.Command{name: 'install'}, complete.Command{name: 'doctor'}], args: complete.Arg{dirs: true}},
		]
		args:     complete.Arg{
			words: ['self']
		}
	}
}

fn complete_words(words []string) string {
	app_completion := demo_command()
	request := ['--']
	for word in words {
		request << word
	}
	return app_completion.complete(request) or { panic(err.msg()) }
}

fn test_sub_commands_and_args() {
	assert complete_words(['demo', '']) == 'run\trun a program\nandroid\nself\n:none'
	assert complete_words(['demo', 'r']) == 'run\trun a program\n:none'
	assert complete_words(['demo', 'android', '']) == 'install\ndoctor\n:dirs'
	assert complete_words(['demo', 'android', 'd']) == 'doctor\n:dirs'
	// no sub commands after positional argument
	assert complete_words(['demo', 'x.w', '']) == 'self\n:none'
	assert complete_words(['demo', 'run', 'x.w', '']) == ':files .w'
}

fn test_flags() {
	assert complete_words(['demo', '-']) == '-v\tverbose output\n-V\tverbose output\n-os\ttarget OS\n-o\n:none'
	assert complete_words(['demo', '-o']) == '-os\ttarget OS\n-o\n:none'
	// flags of a command do not apply to its sub commands
	assert complete_words(['demo', 'run', '-w']) == '-watch\n:none'
	assert complete_words(['demo', '-w']) == ':none'
	assert complete_words(['demo', 'run', '-v']) == ':none'
}

fn test_flag_args() {
	assert complete_words(['demo', '-os', '']) == 'linux\nwindows\nmacos\n:none'
	assert complete_words(['demo', '-os', 'w']) == 'windows\n:none'
	assert complete_words(['demo', '-os=m']) == '-os=macos\n:none'
	assert complete_words(['demo', '-o', '']) == ':files'
	assert complete_words(['demo', '-o=']) == ':files'
	// flag value is not sub command
	assert complete_words(['demo', '-os', 'run', '']) == 'run\trun a program\nandroid\nself\n:none'
	assert complete_words(['demo', '-os=linux', 'r']) == 'run\trun a program\n:none'
	assert complete_words(['demo', '-v', '-os', 'l']) == 'linux\n:none'
	assert complete_words(['demo', '-os', 'linux', 'run', '-os', 'l']) == ':files .w'
	// value flag without value at term cursor
	assert complete_words(['demo', '-v=']) == ':none'
}

fn test_dash_dash() {
	assert complete_words(['demo', '--', '-']) == ':none'
	assert complete_words(['demo', 'run', '--', '']) == ':files .w'
	assert complete_words(['demo', '--', 'r']) == ':none'
}

fn test_short_requests() {
	assert complete_words([]string{}) == 'run\trun a program\nandroid\nself\n:none'
	assert complete_words(['demo']) == 'run\trun a program\nandroid\nself\n:none'
}

fn test_format_skips_bad_words() {
	completion := complete.Completion{
		candidates: [
			complete.Candidate{word: 'a\tb'},
			complete.Candidate{word: ''},
			complete.Candidate{word: 'ok', help: '  tab\there\r\nnext '},
		]
		paths:      .dirs
	}
	assert completion.format(context.@allocator) == 'ok\ttab here\n:dirs'
}

fn test_parse_arg() {
	arg := complete.parse_arg('debug| release |*.w|*.wasm', context.@allocator)
	assert arg.words == ['debug', 'release']
	assert arg.extensions == ['.w', '.wasm']
	assert arg.files
	assert !arg.dirs
	assert complete.parse_arg('dirs', context.@allocator).dirs
	assert complete.parse_arg('files', context.@allocator).files
	assert complete.parse_arg('', context.@allocator).words.len == 0
}

fn test_complete_setup_and_errors() {
	app_completion := complete.Command{
		name: 'my-app'
	}
	script := app_completion.complete(['setup', 'bash'], request: 'compl') or { panic(err.msg()) }
	assert script.contains('_my_app_complete() {')
	assert script.contains(r'my-app compl -- "${words[@]:0:cword}" "$cur"')
	assert script.ends_with('complete -o default -F _my_app_complete my-app')
	for shell in complete.c_supported_shells {
		out := app_completion.complete(['setup', shell]) or { panic(err.msg()) }
		assert !out.contains('@NAME@') && !out.contains('@FN@') && !out.contains('@CMD@')
		assert out.contains('my-app complete')
	}
	unknown := app_completion.complete(['setup', 'cmd']) or { err.msg() }
	assert unknown.starts_with('unknown shell `cmd`')
	usage := app_completion.complete([]string{}) or { err.msg() }
	assert usage == 'usage: my-app complete setup [bash|zsh|fish|powershell]'
}

fn test_request_args() {
	args := ['app', 'complete', '--', 'app', '']
	assert complete.request_args(args) or { panic('none') } == ['--', 'app', '']
	assert complete.request_args(['app', 'complete']) or { panic('none') }.len == 0
	if _ := complete.request_args(['app', 'run', 'x.w']) {
		assert false
	}
	if _ := complete.request_args(['app']) {
		assert false
	}
	flag_args := ['app', '--complete', 'setup', 'zsh']
	assert complete.request_args(flag_args, request: '--complete') or { panic('none') } == ['setup', 'zsh']
	sub_args := ['app', 'android', 'complete', '--', 'app']
	assert complete.request_args(sub_args, request: 'android  complete') or { panic('none') } == ['--', 'app']
	if _ := complete.request_args(['app', 'android', 'x'], request: 'android complete') {
		assert false
	}
}

fn test_setup_requests() {
	app_completion := complete.Command{
		name: 'app'
	}
	for request in ['--complete', '-complete', 'android complete'] {
		for shell in complete.c_supported_shells {
			script := app_completion.complete(['setup', shell], request: request) or { panic(err.msg()) }
			assert script.contains('app ${request} ')
		}
	}
	bad_request := app_completion.setup_script('bash', request: 'a;b') or { err.msg() }
	assert bad_request == 'request `a;b` can only contain ASCII letters, digits and `-_.+`'
	empty_request := app_completion.setup_script('bash', request: ' ') or { err.msg() }
	assert empty_request == '`Config.request` can not be empty'
	spaced := complete.Command{
		name: 'my app'
	}
	bad_name := spaced.setup_script('bash') or { err.msg() }
	assert bad_name == 'program name `my app` can only contain ASCII letters, digits and `-_.+`'
}

struct Devices {
	names []string
}

fn lookup_devices(query complete.Query) []complete.Candidate {
	devices := $to.<Devices>(query.user_data)
	out := []complete.Candidate{@allocator: query.allocator}
	for name in devices.names {
		out << complete.Candidate{
			word: name
			help: 'device'
		}
	}
	// words before cursor should be known
	if query.words.len > 2 && query.words[1] == 'install' {
		out << complete.Candidate{
			word: 'all'
		}
	}
	return out
}

fn test_lookup() {
	app_completion := complete.Command{
		name:     'app'
		flags:    [
			complete.Flag{name: '-device', has_arg: true, arg: complete.Arg{words: ['emulator'], lookup: lookup_devices}},
		]
		commands: [complete.Command{name: 'install', args: complete.Arg{lookup: lookup_devices}}]
	}
	devices := Devices{
		names: ['pixel', 'tablet']
	}
	config := complete.Config{
		user_data: &devices
	}
	assert app_completion.complete(['--', 'app', '-device', ''], config)! == 'emulator\npixel\tdevice\ntablet\tdevice\n:none'
	assert app_completion.complete(['--', 'app', '-device=t'], config)! == '-device=tablet\tdevice\n:none'
	assert app_completion.complete(['--', 'app', 'install', ''], config)! == 'pixel\tdevice\ntablet\tdevice\nall\n:none'
	assert app_completion.complete(['--', 'app', 'install', 'p'], config)! == 'pixel\tdevice\n:none'
}

fn test_sub_command_index() {
	app_completion := demo_command()
	index := app_completion.sub_command_index(['demo', '']) or { -1 }
	assert index == -1
	index = app_completion.sub_command_index(['demo', 'run', '']) or { -1 }
	assert index == 1
	index = app_completion.sub_command_index(['demo', '-os', 'run', '']) or { -1 }
	assert index == -1
	index = app_completion.sub_command_index(['demo', '-v', '-o', 'x', 'android', 'install', '']) or { -1 }
	assert index == 5
	index = app_completion.sub_command_index(['demo', 'x.w', 'run', '']) or { -1 }
	assert index == -1
	index = app_completion.sub_command_index(['demo', '--', 'run', '']) or { -1 }
	assert index == -1
	// the word being completed is not a sub command
	index = app_completion.sub_command_index(['demo', 'run']) or { -1 }
	assert index == -1
}

fn test_program_args() {
	app_completion := complete.Command{
		name:     'demo'
		commands: [
			complete.Command{name: 'run', flags: [complete.Flag{name: '-watch'}], args: complete.Arg{extensions: ['.w']}, has_program_args: true},
		]
	}
	assert app_completion.complete(['--', 'demo', 'run', '']) or { panic(err.msg()) } == ':files .w'
	assert app_completion.complete(['--', 'demo', 'run', '-w']) or { panic(err.msg()) } == '-watch\n:none'
	assert app_completion.complete(['--', 'demo', 'run', 'x.w', '']) or { panic(err.msg()) } == ':files'
	assert app_completion.complete(['--', 'demo', 'run', 'x.w', '-w']) or { panic(err.msg()) } == ':files'
	assert app_completion.complete(['--', 'demo', 'run', 'x.w', 'a', '-watch', 'b']) or { panic(err.msg()) } == ':files'
	index := app_completion.sub_command_index(['demo', 'run', 'x.w', 'run', '']) or { -1 }
	assert index == 1
}
